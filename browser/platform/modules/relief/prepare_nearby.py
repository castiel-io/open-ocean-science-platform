"""Sample NOAA ETOPO 2022 surface at Argo sites and on surrounding 192 km grids."""
from functools import lru_cache
from io import BytesIO
from pathlib import Path
import hashlib
import json
import math
import numpy as np
from PIL import Image
import prepare as etopo

HERE = Path(__file__).resolve().parent


def load_sources(regional):
    for name in ['nearby'] + (['region'] if regional else []):
        manifest = json.loads((HERE / (name + '-files.json')).read_bytes())
        if name == 'nearby':
            sites = manifest['sites']
        for file, digest in manifest['sha256'].items():
            if etopo.MANIFEST['sha256'].setdefault(file, digest) != digest:
                raise ValueError('Conflicting source digests for ' + file)
        etopo.MANIFEST['sources'].extend(manifest['sources'])
    if regional:
        sites = {**{k: v[:3] for k, v in etopo.SITES.items()}, **sites}
    return sites


@lru_cache(None)
def header(ty, tx):
    data = etopo.fetch((etopo.tagname(ty, tx), 0, 4096))
    with Image.open(BytesIO(data)) as image:
        tags = dict(image.tag_v2)
        assert image.size == (3600, 3600) and tags[317] == 3 and tags[259] == 8
        assert tags[322] == tags[323] == etopo.BLOCK and tags[339] == (3,)
        assert tags[33922][3:5] == (tx*15-180, 90-ty*15)
        assert tags[33550][:2] == (1/etopo.RES, 1/etopo.RES)
        assert tags[42113] == '-99999' and 4326 in tags[34735]
    return tags


def sample(col, row):
    # Keep the longitude interval continuous, wrapping only the source tile.
    x0, y0 = math.floor(col.min()), math.floor(row.min())
    x1, y1 = math.floor(col.max())+2, math.floor(row.max())+2
    area = np.full((y1-y0, x1-x0), np.nan)
    for ty, tx, i, j in etopo.needed((x0, y0, x1, y1)):
        tags = header(ty, tx % 24)
        k = i*15+j
        tile = etopo.tagname(ty, tx % 24)
        block = etopo.unpack(etopo.fetch((tile, tags[324][k], tags[325][k])))
        x, y = tx*3600+j*etopo.BLOCK, ty*3600+i*etopo.BLOCK
        a, b = max(x0, x), max(y0, y)
        c, d = min(x1, x+etopo.BLOCK, (tx+1)*3600), min(y1, y+etopo.BLOCK, (ty+1)*3600)
        area[b-y0:d-y0, a-x0:c-x0] = block[b-y:d-y, a-x:c-x]
    assert np.isfinite(area).all() and area.min() > -11500 and area.max() < 9000
    x, y = col-x0, row-y0
    i, j = y.astype(int), x.astype(int)
    fy, fx = y-i, x-j
    top = (1-fx)*area[i,j]+fx*area[i,j+1]
    bottom = (1-fx)*area[i+1,j]+fx*area[i+1,j+1]
    return -(1-fy)*top-fy*bottom


def region_coords(lat, lon):
    east = np.linspace(-96, 96, 97)[None,:]/etopo.R
    north = np.linspace(96, -96, 97)[:,None]/etopo.R + math.radians(lat)
    x = lon + np.degrees(np.arctan2(np.sin(east), np.cos(east)*np.cos(north)))
    y = np.degrees(np.arcsin(np.cos(east)*np.sin(north)))
    return (x+180)*etopo.RES-.5, (90-y)*etopo.RES-.5


def generate(regional):
    out = HERE / ('region' if regional else 'nearby')
    out.mkdir(exist_ok=True)
    grids, data = {}, bytearray()
    for key, (lat, lon, name) in load_sources(regional).items():
        coords = region_coords(lat, lon) if regional else etopo.coords(lat, lon, name, 1)
        z = sample(*coords)
        h, w = z.shape
        grids[key] = dict(lat=lat, lon=lon, w=w, h=h, region=name)
        data.extend((np.rint(z).astype('<i2') if regional else z.astype('<f4')).tobytes())
    meta = dict(sha256=hashlib.sha256(data).hexdigest(), sites=grids)
    (out / ('depth.i16' if regional else 'depth.f32')).write_bytes(data)
    (out / 'sites.json').write_bytes((json.dumps(meta, indent=2, ensure_ascii=False)+'\n').encode('utf8'))
    print(out.name, len(grids), 'sites,', len(data), 'bytes', meta['sha256'])


if __name__ == '__main__':
    generate(False)
    generate(True)
