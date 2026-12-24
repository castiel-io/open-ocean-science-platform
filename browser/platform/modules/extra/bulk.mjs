// Build the original Tethys browser pool and worker into the parent worker.
// All source and Wasm bytes are embedded by pack-worker.mjs at build time.
import {readFileSync} from 'node:fs'
import {root} from '../../paths.mjs'
const source=p=>readFileSync(root+'/'+p,'utf8').replaceAll('\r\n','\n')
const kernel=source('_build/js/release/build/bulk/bulk.js').replace(/export \{([^}]+)\}\s*;?\s*$/,(_,pairs)=>
  'return {'+pairs.split(',').map(s=>s.trim().split(' as ').reverse().join(':')).join(',')+'}')
const worker='const embeddedBulk=(()=>{\n'+kernel+'\n})();\n'+source('browser/bulk-worker.mjs')
  .replace(/^const port = .*;$/m,'const port = self;')
  .replace('await import("../_build/js/release/build/bulk/bulk.js")','embeddedBulk')
const pool=source('browser/bulk.mjs')
  // Nested module workers on an opaque file:// origin can fail the CORS check.
  // The embedded child has no imports or top-level await, so use a classic worker.
  .replace('{type:"module"}','{type:"classic"}')
  .replace(/^export /gm,'')
  .replace(/const workerURL = [\s\S]*?(?=function budget\()/,
    'const node=false;\nfunction compile(){return WebAssembly.compile(decode(wasmBytes))}\n')
  .replace('node ? import("node:worker_threads").then(m=>m.Worker) : Worker','Worker')
if(/\b(?:export |import\s*\(|import\.meta|fetch\()/.test(worker+pool)||
   !worker.includes('embeddedBulk;')||!pool.includes('function createBatchPool(')||!pool.includes('{type:"classic"}'))
  throw Error('Unexpected bulk module format. Check the offline worker bindings.')
export const bulkCode=`
function openOfflinePool(checked,count){
  ${pool}
  const workerURL=URL.createObjectURL(new Blob([${JSON.stringify(worker)}],{type:'text/javascript'}))
  try{
    const pool=createBatchPool({backend:checked?'checked':'js',workers:count,chunkRows:1024,maxJobs:1,maxRows:65536})
    return {evaluate:pool.evaluate,stats:pool.stats,async close(){
      try{await pool.close()}finally{URL.revokeObjectURL(workerURL)}
    }}
  }catch(error){URL.revokeObjectURL(workerURL);throw error}
}
`
