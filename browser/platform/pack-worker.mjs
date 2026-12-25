import {gzipSync} from 'node:zlib'
import {createHash} from 'node:crypto'
import {bulkCode} from './modules/extra/bulk.mjs'
import {readFileSync as read} from 'node:fs'
import {root,here} from './paths.mjs'
function lib(name,src){
  return 'const '+name+'=(()=>{\n'+read(root+'/_build/js/release/build/'+src,'utf8').replace(/export \{([^}]+)\}\s*;?\s*$/,(_,pairs)=>'return {'+pairs.split(',').map(s=>s.trim().split(' as ').reverse().join(':')).join(',')+'}')+'\n})();\n'
}
const wasm=read(root+'/_build/wasm-gc/release/build/bulk/bulk.wasm').toString('base64')
const code=['argo','environment','hydro','catalog','cache','study','workflow'].map(name=>read(root+'/browser/'+name+'.mjs','utf8').replaceAll('\r\n','\n')
  .replace(/import\s*\{([^}]+)\}\s*from\s*"(.*?)";/g,(_,ids,path)=>path.includes('engine.js')?'const {'+(name==='study'?'runStudy':ids)+'}=engine;':'')
  .replace(/\bdigest\b/g,w=>name==='workflow'?'isDigest':w)
  .replace(/^export /gm,'')).join('\n')
const text = name => read(here + name, 'utf8').replaceAll('\r\n','\n')
const trackText = text('data/tracks.txt')
const sample=text('data/regional.json'),normals=text('data/woa-january.json')
const audit=JSON.parse(text('data/regional-check.json'))
const sha=s=>createHash('sha256').update(s).digest('hex')
if(sha(text('src/regional-stats.js'))!==audit.model||sha(sample)!==audit.sample||sha(normals)!==audit.grid)throw Error('Regional data and verification record disagree')
const archive=gzipSync(JSON.stringify({data:JSON.parse(sample),grid:JSON.parse(normals),audit}),{level:9}).toString('base64')
export function packWorker({headers,demo,additions}) {
  demo = {...demo, additions, origins: JSON.parse(text('data/profiles.json'))}
  return 'const regionalArchive='+JSON.stringify(archive)+';\n'+text('src/regional-stats.js')+'\n;'+lib('engine','browser/engine/engine.js')+lib('bulk','bulk/bulk.js')+code+
  '\nconst trackText='+JSON.stringify(trackText)+';\n'+text('src/catalog-worker.js')+  '\nconst headers='+JSON.stringify(headers)+',demo='+JSON.stringify(demo)+',wasmBytes="'+wasm+'";\n'+bulkCode+(headers.remote?text('src/remote-atlas.js'):'')+'\n;'+text('src/hdf.js')+'\n;'+text('src/grid-worker.js')+'\n;'+text('src/propagation.js')+'\n;'+text('src/path-run.js')+'\n;'+text('src/local-worker.js')
}
