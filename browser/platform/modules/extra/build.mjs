import {readFileSync as read,writeFileSync as write,mkdirSync as mkdir,copyFileSync as copy,readdirSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {join} from 'node:path'
import {root,scratch,compile} from '../../paths.mjs'
const here=fileURLToPath(new URL('.',import.meta.url))
const tmp=join(scratch,'extra')
mkdir(tmp,{recursive:true})
process.chdir(tmp)
const get=p=>read(root+'/'+p,'utf8').replaceAll('\r\n','\n')
mkdir('build/adapter',{recursive:true})
for(const f of ['moon.mod','LICENSE'])copy(root+'/'+f,'build/'+f)
const modules=['argo','currents','profiles','globe','acoustics','seawater','optics','seaice','sealevel']
for(const name of modules){
  mkdir('build/'+name,{recursive:true})
  for(const file of readdirSync(root+'/'+name))if(file==='moon.pkg'||file.endsWith('.mbt')&&!file.endsWith('test.mbt'))
    copy(root+'/'+name+'/'+file,'build/'+name+'/'+file)
}
write('build/adapter/moon.pkg','import {\n'+modules.filter(k=>!['profiles','globe','seawater'].includes(k)).map(m=>'  "castiel-io/tethys/'+m+'",').join('\n')+'\n  "moonbitlang/core/string",\n}\npkgtype(kind: "foreign_library")\nsupported_targets = "+js"\noptions(link: { "js": { "format": "esm" } })\n')
const cmd=id=>get('cmd/'+id+'/main.mbt')
function part(name,a,b){
  const text=cmd(name),i=text.indexOf(a),j=text.indexOf(b,i)
  if(i<0||j<0||text.indexOf(a,i+1)!==-1)throw Error(name+' missing or ambiguous region '+a+' to '+b)
  return text.slice(i,j)
}
// Reuse the CLI's JSON field names and validation, with in-memory input/output.
function adapt(text, edits) {
  for (const [pattern, replacement, expected = 1] of edits) {
    let count = 0
    text = text.replaceAll(pattern, () => { count++; return replacement })
    if (count !== expected) throw Error('Unexpected CLI adapter input for ' + pattern)
  }
  if (/\bprintln\(|@localfile\.|@flow\.|@model\./.test(text))
    throw Error('Unadapted CLI output or dependency')
  return text
}
const cf=adapt(part('cf','  let (format, signature_offset)','\n}\n'),[
  ['println(result.stringify())','return result.stringify()',2],
  ['    return result.stringify()\n    return','    return result.stringify()'],
  [/    @localfile\.diagnostic\([\s\S]*?\n    return/g,'    fail("container")']
])
const flow=adapt(part('currents','  guard settings.valid()','\n}\n'),[
  ['println(header.stringify())','let output = [header]'],
  ['println(row.stringify())','output.push(row)']
])
const optics=adapt(part('optics','  let synthetic =','  for row in output'),[
  ['@model.','@optics.',2]
])
const bridge=[part('bottom','fn report(','fn run()'),part('multipath','fn arrival(','fn run()'),
'fn variable(data : Bytes, name : String, units : String) -> String raise {\n'+cf+'\n}',
'fn particles(text : String, lon : Double, lat : Double, time : Double, dt : Double, steps : Int, diff : Double, seed : Int, n : Int) -> String raise {\n  let synthetic = false\n  let field = @currents.parse_grid(text)\n  let start : @currents.Position = {lon,lat,}\n  let settings : @currents.Run = {dt_s:dt, steps, diffusivity_m2_s:diff, seed,}\n'+flow+'\n  Json::array(output).stringify()\n}',
'fn months(chl : String, kd : String, start : Int, baseline : Int, factor : Double, bottom : Double, depth : Double) -> String raise {\n'+optics+'  Json::array(output).stringify()\n}',
read(here+'bridge.mbt','utf8')].join('\n///|\n')
write('build/adapter/bridge.mbt',bridge)
compile('adapter','js',join(tmp,'build'))
const built=read('build/_build/js/release/build/adapter/adapter.js','utf8')
const names=built.match(/export\s*\{([^}]+)\};?\s*$/)
if(!names)throw Error('missing exports')
write(here+'bundle.js','const Extra=(()=>{\n'+built.slice(0,names.index)+'\nreturn {'+names[1].split(',').map(s=>s.trim().split(' as ').reverse().join(':')).join(',')+'}\n})();\n')
