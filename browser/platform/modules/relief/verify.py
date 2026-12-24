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


js="""
const assert=require('node:assert/strict')
require('./bundle.js')
const entries=Object.entries(StationRelief)
for (const [,tile] of entries) assert.equal(typeof Object.getOwnPropertyDescriptor(tile,'z').get,'function')
for (const [,tile] of entries) {
  const depths=tile.z
  assert(depths instanceof Float32Array)
  assert.equal(tile.z,depths)
  assert.equal(Object.getOwnPropertyDescriptor(tile,'z').get,undefined)
}
console.log(JSON.stringify(StationRelief, (k,v)=> k==='z'?Array.from(v):v))
"""
tiles=json.loads(subprocess.check_output(['node','-e',js],cwd=HERE))
manifest=json.loads((HERE/'sites.json').read_text(encoding='utf8'))
assert list(tiles)==list(manifest['sites'])
assert hashlib.sha256((HERE/'depth.f32').read_bytes()).hexdigest()==manifest['sha256']
total=0
for name,t in tiles.items():
    assert all(t[k]==v for k,v in manifest['sites'][name].items())
    assert t['region'] and t['source']=='NOAA ETOPO 2022'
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
    # At depths over 8192 m one Float32 step is 1/1024 m. Check every
    # sample against half its own step plus 0.1 µm for reprojection.
    tolerance = np.spacing(np.abs(np.asarray(z, dtype=np.float32))) * .5 + 1e-7
    assert np.all(results <= tolerance)
    total+=len(results)
print('PASS',len(tiles),'sites,',total,'depths,',len(blocks),'source blocks')
