let directory,priorPatch,lastStudy,activeFiles
const directoryLimit=512*1024*1024
const trackIndex=new Blob([trackText])
function selectDirectory(key){
  if(key==='current')return {index:activeFiles}
  if(key==='loaded'){
    if(!directory)throw Error('请先导入目录或缓存。')
    return directory
  }
  return {index:trackIndex}
}
async function openDirectory(file,kind){
  let next
  if(kind==='cache')next={cacheFile:file,grid:await openCache(file)}
  else if(kind==='patch'){
    if(!directory)throw Error('请先导入目录或缓存。')
    if(file.size>9*1024*1024)throw Error('更新文件不能超过 9 MB。')
    const base=await openCache(directory.cacheFile||await buildCache(directory.index))
    const doc=JSON.parse(await file.text())
    const {file:cacheFile,patch,...stats}=await base.update(Array.isArray(doc)?file:doc)
    next={cacheFile,grid:await openCache(cacheFile),stats,patch}
  }else next={index:file,grid:await buildGrid(file,directoryLimit)}
  const rows=await next.grid.query({limit:100})
  directory=next
  priorPatch=next.patch||null
  return {rows,stats:next.stats||null,total:next.grid.total,blocks:next.grid.blocks}
}
async function queryCatalog(d){
  const dir=selectDirectory(d.src)
  // A replacement worker holds the last input, never the lost in-memory grid.
  if(dir===directory&&!dir.grid)
    dir.grid=dir.cacheFile?await openCache(dir.cacheFile):await buildGrid(dir.index,directoryLimit)
  const rows=dir.grid?await dir.grid.query(d.options):await search({index:dir.index,options:d.options})
  return rows
}
async function snapshotRun(d){
  const dir=selectDirectory(d.src),opts=dir===directory?d.filters||{}:{}
  const source=dir.index?{index:dir.index}:{cacheFile:dir.cacheFile}
  const files=d.stagedFiles??(d.files?.length?d.files:batch)
  const indices=d.indices?.length?d.indices:files.map((_,i)=>i)
  if(!indices.every(i=>Number.isInteger(i)&&i>=0&&i<files.length)||new Set(indices).size!==indices.length)throw Error('请依次填入不同的文件序号。')
  let rows
  if(d.snapshot){
    if(d.snapshot.size>2*1024*1024)throw Error('断面快照不能超过 2 MB。')
    const snapshot=await d.snapshot.text(),keys=JSON.parse(snapshot)?.manifest?.stations
    if(!Array.isArray(keys)||keys.length<2||keys.length>32)throw Error('快照格式或站位数不正确。')
    const ordered=keys.map(s=>{
      const matches=files.filter(f=>f.name===s.entry.file.split('/').pop())
      if(matches.length!==1)throw Error('请加载与快照配套的原始文件。缺少或重名的文件为 '+s.entry.file.split('/').pop())
      return matches[0]
    })
    rows=await replayStudy({...source,snapshot,files:ordered,atlas})
  }else{
    const [summary,...hits]=await queryCatalog({src:d.src,options:{...opts,limit:4096}})
    if(summary.matched>4096)throw Error('请在浮标目录中先将范围缩小到 4096 条以内。')
    const sources=indices.map(i=>{
      const file=files[i],found=hits.filter(row=>row.file.split('/').pop()===file.name)
      if(found.length!==1)throw Error('目录中未找到唯一对应的 '+file.name+'。请核对目录来源和筛选条件。')
      return {path:found[0].file,file}
    })
    rows=await study({...source,options:opts,atlas,sources,section:d.depths.split(',').map(Number),bearing:d.bearing,science:d.science,levels:d.levels})
  }
  const text=saveStudy(rows)
  const comparison=d.compare&&lastStudy?compareStudies(lastStudy,rows):null
  if(d.compare&&!lastStudy)throw Error('请先复算或回放一条基准断面。')
  // Experiment results become a comparison baseline only after the UI commits.
  if(!d.stagedFiles)lastStudy=rows.filter(r=>r.kind==='study'||r.kind==='section_station')
  return {rows,snapshot:text,comparison}
}
