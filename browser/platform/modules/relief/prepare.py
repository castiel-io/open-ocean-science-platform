"""Prepare 52 x 44.8 km patches for nine public Argo profiles. Only NOAA byte ranges go online."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
import hashlib, json, math, os, subprocess, zlib
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent
CACHE = Path(os.environ.get('TETHYS_ROOT', ROOT.parents[3]))/'_build/platform/relief/tiles'
CACHE.mkdir(parents=True, exist_ok=True)
SERVER = 'https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/15s_surface_elev_gtif/'
# Public GDAC profile coordinates only. No runtime user inputs, local data files or URLs.
SITES = {
    '5900400/1': (-32.436,-133.408),
    '5900400/10': (-32.215,-133.103),
    '5900400/20': (-32.805,-134.371),
    '5904468/1': (-66.007,0.058),
    '5904676/1': (-48.277,79.77),
    '6902746/1': (20.130,-60.140),
    '6902746/10': (19.242,-59.534),
    '6902757/1': (21.966,-59.597),
    '6904086/1': (78.26371666666667,9.006555),
}
R = 6371.0
RES = 240
BLOCK = 256
MANIFEST = json.loads((ROOT/'files.json').read_text(encoding='utf8'))


def url(tag):
    return SERVER+'ETOPO_2022_v1_15s_'+tag+'_surface.tif'


def fetch(args):
    tag,offset,size=args
    file = CACHE/f'{tag}-{offset}-{size}.dat'
    expected = MANIFEST['sha256'][file.name]
    if url(tag) not in MANIFEST['sources']:
        raise ValueError('Unknown source '+tag)
    if file.is_file():
        raw = file.read_bytes()
    else:
        raw = subprocess.check_output(['curl','--silent','--fail','--show-error','--location',
                                       '--max-time','15','--retry','1','--max-filesize',str(size),
                                       '--range',f'{offset}-{offset+size-1}',url(tag)])
    if len(raw) != size or hashlib.sha256(raw).hexdigest() != expected:
        raise ValueError('Source bytes changed for '+file.name)
    if not file.is_file():
        file.write_bytes(raw)
    return raw


def coords(lat,lon):
    # Local unit sphere with east, north and zenith axes, compatible with the globe mesh.
    step=math.pi*R/(180*RES)
    w=2*round(26/(step*math.cos(math.radians(lat))))+1
    h=2*round(22.4/step)+1
    east=np.linspace(-26,26,w)[None,:]/R
    north=np.linspace(22.4,-22.4,h)[:,None]/R
    phi=math.radians(lat)
    a=np.sin(east)
    b=np.cos(east)*np.sin(north+phi)
    c=np.cos(east)*np.cos(north+phi)
    y=np.degrees(np.arcsin(b))
    x=lon+np.degrees(np.arctan2(a,c))
    assert abs(y[h//2,w//2]-lat)<1e-10 and abs(x[h//2,w//2]-lon)<1e-10
    col=(x+180)*RES-.5
    row=(90-y)*RES-.5
    return col,row


def tagname(ty,tx):
    lat,lon=90-ty*15,tx*15-180
    return ('N' if lat>=0 else 'S')+f'{abs(lat):02}'+('E' if lon>=0 else 'W')+f'{abs(lon):03}'


def limits(col,row):
    return int(col.min()),int(row.min()),int(col.max())+2,int(row.max())+2


def tile_keys(bounds):
    x0,y0,x1,y1=bounds
    for ty in range(y0//3600,(y1-1)//3600+1):
        for tx in range(x0//3600,(x1-1)//3600+1):
            yield ty,tx


def needed(bounds):
    x0,y0,x1,y1=bounds
    for ty,tx in tile_keys(bounds):
        x=tx*3600
        y=ty*3600
        for i in range(max(0,y0-y)//BLOCK, (min(3600,y1-y)-1)//BLOCK+1):
            for j in range(max(0,x0-x)//BLOCK,(min(3600,x1-x)-1)//BLOCK+1):
                yield ty,tx,i,j


def unpack(raw):
    # Float TIFF predictor 3 uses horizontal byte differences across all planes.
    view=np.frombuffer(zlib.decompress(raw),np.uint8).reshape(BLOCK,BLOCK*4)
    pred=view.cumsum(axis=1,dtype=np.uint8).reshape(BLOCK,4,BLOCK)
    return np.ascontiguousarray(pred.transpose(0,2,1)).view('>f4')[:,:,0]


def prepare():
    grids={k:coords(*ll) for k,ll in SITES.items()}
    keys=sorted({key for grid in grids.values() for key in needed(limits(*grid))})
    tiles=sorted({k[:2] for k in keys})
    headers={}
    jobs=[]
    with ThreadPoolExecutor(4) as pool:
        for t,data in zip(tiles,pool.map(fetch,[(tagname(*t),0,4096) for t in tiles])):
            im=Image.open(BytesIO(data))
            tags=im.tag_v2
            assert im.size==(3600,3600) and tags[317]==3 and tags[259]==8
            assert tags[322]==tags[323]==BLOCK and tags[339]==(3,)
            assert tags[33922][3:5]==(t[1]*15-180,90-t[0]*15)
            assert tags[33550][:2]==(1/RES,1/RES)
            assert tags[42113]=='-99999'
            headers[t]=tags
        for ty,tx,i,j in keys:
            tags=headers[(ty,tx)]
            jobs.append((tagname(ty,tx),tags[324][i*15+j],tags[325][i*15+j]))
        print(len(tiles),'NOAA tiles,',len(keys),'blocks,',sum(k[2] for k in jobs),'bytes',flush=True)
        rawblocks=dict(zip(keys,pool.map(fetch,jobs)))
    blocks={key:unpack(raw) for key,raw in rawblocks.items()}
    payload={}
    depths=bytearray()
    for site,(col,row) in grids.items():
        x0,y0,x1,y1=limits(col,row)
        area=np.full((y1-y0,x1-x0),np.nan)
        for key in needed((x0,y0,x1,y1)):
            ty,tx,i,j=key
            y=ty*3600+i*BLOCK
            x=tx*3600+j*BLOCK
            a,b=max(x0,x),max(y0,y)
            c,d=min(x1,x+BLOCK,(tx+1)*3600),min(y1,y+BLOCK,(ty+1)*3600)
            area[b-y0:d-y0,a-x0:c-x0]=blocks[key][b-y:d-y,a-x:c-x]
        assert np.isfinite(area).all() and area.min()>-11500 and area.max()<9000
        x,y=col-x0,row-y0
        i,j=y.astype(int),x.astype(int)
        fy,fx=y-i,x-j
        top=(1-fx)*area[i,j]+fx*area[i,j+1]
        bottom=(1-fx)*area[i+1,j]+fx*area[i+1,j+1]
        z=(-(1-fy)*top-fy*bottom).astype('<f4')
        h,w=z.shape
        assert z.min()>=-area.max()-0.001 and z.max()<=-area.min()+0.001
        lat,lon=SITES[site]
        print(site,w,h,'min, center, max:',z.min(),z[h//2,w//2],z.max())
        payload[site]=dict(lat=lat,lon=lon,w=w,h=h)
        depths.extend(z.tobytes())
    metadata=dict(sha256=hashlib.sha256(depths).hexdigest(),sites=payload)
    (ROOT/'depth.f32').write_bytes(depths)
    (ROOT/'sites.json').write_bytes((json.dumps(metadata,indent=2)+'\n').encode('utf8'))


if __name__=='__main__':
    prepare()
