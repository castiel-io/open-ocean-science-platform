"""Verify nearby and regional grids offline via libtiff and a spherical tangent basis."""
from functools import lru_cache
from io import BytesIO
import hashlib
import json
import math
import struct
import numpy as np
from PIL import Image
from prepare_nearby import HERE, etopo, load_sources


def checked(name):
    data = (etopo.CACHE/name).read_bytes()
    assert hashlib.sha256(data).hexdigest() == etopo.MANIFEST['sha256'][name]
    return data


@lru_cache(None)
def header(name):
    with Image.open(BytesIO(checked(name+'-0-4096.dat'))) as image:
        return dict(image.tag_v2)


@lru_cache(64)
def pixels(ty, tx, index):
    north, west = 90-ty*15, tx*15-180
    name = f'{"N" if north>=0 else "S"}{abs(north):02}{"E" if west>=0 else "W"}{abs(west):03}'
    h = header(name)
    assert h[33922][3:5] == (west, north)
    raw = checked(f'{name}-{h[324][index]}-{h[325][index]}.dat')
    # Wrap one original compressed block in a one-tile TIFF, decoded by libtiff.
    tags = {256:(4,256), 257:(4,256), 258:(3,32), 259:(3,8), 262:(3,1), 277:(3,1),
            284:(3,1), 317:(3,3), 322:(4,256), 323:(4,256), 324:(4,512), 325:(4,len(raw)), 339:(3,3)}
    tiff = b'II*\x00\x08\x00\x00\x00' + struct.pack('<H',len(tags))
    for k, (t,v) in sorted(tags.items()):
        tiff += struct.pack('<HHII',k,t,1,v)
    with Image.open(BytesIO(tiff.ljust(512,b'\x00')+raw)) as image:
        return np.array(image)


def elevation(x, y):
    ty, row = divmod(y, 3600)
    tx, col = divmod(x % 86400, 3600)
    block = pixels(ty, tx, (row//256)*15 + col//256)
    return float(block[row % 256, col % 256])


def verify(regional):
    root = HERE/('region' if regional else 'nearby')
    expected = load_sources(regional)
    meta = json.loads((root/'sites.json').read_bytes())
    raw = (root/('depth.i16' if regional else 'depth.f32')).read_bytes()
    assert hashlib.sha256(raw).hexdigest() == meta['sha256']
    assert list(meta['sites']) == list(expected)
    values = np.frombuffer(raw, dtype='<i2' if regional else '<f4')
    start, worst = 0, 0.
    for key, grid in meta['sites'].items():
        assert list(expected[key]) == [grid['lat'], grid['lon'], grid['region']]
        lat, lon = map(math.radians, (grid['lat'], grid['lon']))
        h, w = grid['h'], grid['w']
        assert h == 97 and w == (97 if regional else 2*round(26*43200/(6371*math.pi*math.cos(lat)))+1)
        up = np.array([math.cos(lat)*math.cos(lon), math.cos(lat)*math.sin(lon), math.sin(lat)])
        east = np.array([-math.sin(lon), math.cos(lon), 0.])
        north = np.cross(up, east)
        dx, dy = (96, 96) if regional else (26, 22.4)
        a = np.linspace(-dx, dx, w)[None,:,None]/6371
        b = np.linspace(dy, -dy, h)[:,None,None]/6371
        xyz = east*np.sin(a) + (up*np.cos(b)+north*np.sin(b))*np.cos(a)
        u, v, z = xyz.transpose(2,0,1)
        xs = (180+np.degrees(np.arctan2(v,u)))*240-.5
        ys = (90-np.degrees(np.arctan2(z,np.hypot(u,v))))*240-.5
        for x, y, depth in zip(xs.flat, ys.flat, values[start:start+h*w]):
            i, j = math.floor(x), math.floor(y)
            fx, fy = x-i, y-j
            left = elevation(i,j)*(1-fy) + elevation(i,j+1)*fy
            right = elevation(i+1,j)*(1-fy) + elevation(i+1,j+1)*fy
            error = abs(left*(1-fx) + right*fx + float(depth))
            assert error <= (0.5 if regional else float(np.spacing(abs(depth)))/2) + 1e-7, (key, x, y, error)
            worst = max(worst, error)
        start += h*w
    assert start == len(values)
    print(root.name, len(expected), 'sites,', start, 'nodes, max encoding difference (m)', worst)


if __name__ == '__main__':
    verify(False)
    verify(True)
