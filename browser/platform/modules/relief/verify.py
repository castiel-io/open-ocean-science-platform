"""Check all exported samples against libtiff decoding and a second coordinate calculation."""
import hashlib, json, math, os, struct, subprocess
from io import BytesIO
from pathlib import Path
from PIL import Image
import numpy as np

HERE=Path(__file__).resolve().parent
data=json.loads((HERE/'files.json').read_text(encoding='utf8'))
cache=Path(os.environ.get('TETHYS_ROOT', HERE.parents[3]))/'_build/platform/relief/tiles'
headers={}
blocks={}
for file,digest in data['sha256'].items():
    buf=(cache/file).read_bytes()
    assert hashlib.sha256(buf).hexdigest()==digest
    key,offset,size=file.removesuffix('.dat').split('-')
    if int(offset)==0:
        with Image.open(BytesIO(buf)) as im:
            headers[key]=dict(im.tag_v2)


def libtiff_block(tag,b):
    # Repackage a compressed TIFF tile as one complete one-block TIFF.
    tags={256:(4,256),257:(4,256),258:(3,32),259:(3,8),262:(3,1),277:(3,1),
          284:(3,1),317:(3,3),322:(4,256),323:(4,256),324:(4,512),325:(4,len(b)),339:(3,3)}
    data=b'II*\x00\x08\x00\x00\x00'+struct.pack('<H',len(tags))
    for k,(t,v) in sorted(tags.items()):
        data+=struct.pack('<HHII',k,t,1,v)
    with Image.open(BytesIO(data.ljust(512,b'\x00')+b)) as im:
        return np.asarray(im).copy()


def raw(row,col):
    north=90-(row//3600)*15
    west=(col//3600)*15-180
    tag=f'{"S" if north<0 else "N"}{abs(north):02}{"W" if west<0 else "E"}{abs(west):03}'
    y,x=row%3600,col%3600
    block=(y//256)*15+x//256
    if (tag,block) not in blocks:
        h=headers[tag]
        file=f'{tag}-{h[324][block]}-{h[325][block]}.dat'
        blocks[(tag,block)]=libtiff_block(tag,(cache/file).read_bytes())
    return float(blocks[tag,block][y%256,x%256])


js="require('./bundle.js');console.log(JSON.stringify(StationRelief))"
tiles=json.loads(subprocess.check_output(['node','-e',js],cwd=HERE))
assert set(tiles)=={'5900400/1','5900400/10','5900400/20','5904468/1','5904676/1','6902746/1','6902746/10','6902757/1','6904086/1'}
total=0
for name,t in tiles.items():
    lat,lon=map(math.radians,(t['lat'],t['lon']))
    z,w,h=t['z'],t['w'],t['h']
    assert w%2==h%2==1 and len(z)==w*h
    east=np.array([-math.sin(lon),math.cos(lon),0.])
    up=np.array([math.cos(lon)*math.cos(lat),math.sin(lon)*math.cos(lat),math.sin(lat)])
    north=np.cross(up,east)
    a,b=np.meshgrid(np.linspace(-26,26,w),np.linspace(22.4,-22.4,h))
    a=a[:,:,None]/6371.
    b=b[:,:,None]/6371.
    xyz=east*np.sin(a)+north*np.cos(a)*np.sin(b)+up*np.cos(a)*np.cos(b)
    u,v,s=xyz.transpose(2,0,1)
    xs=(180+np.degrees(np.arctan2(v,u)))*240-.5
    ys=(90-np.degrees(np.arctan2(s,np.hypot(u,v))))*240-.5
    results=[]
    for y,x,value in zip(ys.flat,xs.flat,z):
        iy,ix=int(y),int(x)
        fy,fx=y-iy,x-ix
        left=raw(iy,ix)*(1-fy)+raw(iy+1,ix)*fy
        right=raw(iy,ix+1)*(1-fy)+raw(iy+1,ix+1)*fy
        results.append(abs(left*(1-fx)+right*fx+value))
    print(name,len(results),'max abs depth error (m)',max(results))
    assert max(results)<.00025
    total+=len(results)
print('PASS',len(tiles),'sites,',total,'depths,',len(blocks),'source blocks')
