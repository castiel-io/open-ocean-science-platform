// Data tools are staged against verified inputs. The active worker batch,
// visible selection and result tables stay untouched until the caller commits.
const {captureDataView,prepareDataView,applyDataView,backupDataView}=(()=>{
  function check(ok){if(!ok)throw Error('invalid')}
  function supported(ok){if(!ok)throw Error('unsupported')}
  function shape(v,keys){
    check(v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).length===keys.length&&keys.every(k=>Object.hasOwn(v,k)))
  }
  function text(v,max=128){return typeof v==='string'&&v.length<=max&&!/[\x00-\x1f]/.test(v)}
  function within(n,a,b){return Number.isFinite(n)&&n>=a&&n<=b}
  function checkStudy({kind,inputs:v,action,format,cursor},data){
    const batch=kind==='batch',line=kind==='transect'
    check(batch||line||kind==='catalog')
    check(action===null||action==='run'||batch&&action==='front')
    check(format==='results'||format==='snapshot'&&kind==='catalog'&&action==='run')
    if(action&&(!line||v.surveyLine==='custom'))check(!data.localCast&&data.names.length>=2&&data.names.length<=32)
    const extra=line?v.surveyLine==='custom'?['surveyLine','fileOrder']:['surveyLine']:batch?['threshold']:['fileOrder','studySrc']
    shape(v,['depths','bearing','raySet','studyLevels',...extra])
    check(Object.values(v).every(s=>text(s,1024)&&s.length))
    for(const k of ['depths','bearing','raySet',...extra.filter(k=>k==='threshold'||k==='fileOrder')])check(/^[\d., +eE-]+$/.test(v[k]))
    check(['yes','no'].includes(v.studyLevels)&&within(+v.bearing,0,360))
    const depths=csvNums(v.depths),a=csvNums(v.raySet)
    check(depths.length<=64&&depths.every((x,i)=>within(x,0,12000)&&(!i||x>depths[i-1])))
    check(a.length===3&&within(a[0],0,12000)&&within(a[1],0,12000)&&a[0]<a[1]&&within(a[2],.1,10))
    if(line){
      const {preset,order}=Transect.request(v)
      check(preset||order.every(i=>i<=data.names.length))
      if(!action)check(cursor===null)
      else check(Array.isArray(cursor)&&cursor.length===2&&cursor.every(Number.isInteger)&&
        within(cursor[0],0,order.length-1)&&within(cursor[1],0,depths.length-1))
    }else if(batch)check(Number.isFinite(+v.threshold)&&+v.threshold>0)
    else{
      const order=csvNums(v.fileOrder)
      check(v.studySrc==='demo'&&order.length>=2&&order.length<=32&&new Set(order).size===order.length&&
        order.every(i=>Number.isInteger(i)&&within(i,1,action?data.names.length:32)))
    }
  }
  function checkQuery({src,view,mode,query,ran}){
    check(['current','demo'].includes(src)&&['list','track'].includes(view)&&typeof ran==='boolean')
    check(mode==='results'||src==='demo'&&mode==='cache')
    check(ran||src==='current'&&view==='list')
    const fields=['wmo','direction','cycle','near','box','since','until','updatedFrom','updatedTo','limit']
    check(query&&typeof query==='object'&&!Array.isArray(query)&&Object.keys(query).every(k=>fields.includes(k)&&text(query[k])))
    check(!query.direction||['A','D'].includes(query.direction))
    check(!query.limit||/^\d{1,9}$/.test(query.limit)&&+query.limit<=100000)
    return catalogOptions(query,view)
  }
  function captureDataView(){
    if(topic==='variable'){
      supported(cfData&&!cfData.error&&text(cfSettings.name,1024)&&
        (cfData.values?cfSettings.name===cfData.name:cfData.kind==='signature'&&cfSettings.name===''))
      const options={file:'0',...cfSettings}
      return {options,files:options.file==='custom'?[variableFile]:[]}
    }
    if(topic==='series'){
      if(!seriesOutput)return {options:null,files:[]}
      const {type,files}=seriesOutput
      supported(files?.length&&seriesOutput.rows?.length)
      return {options:{type,group:seriesOptions(seriesOutput)?.value??'all'},files}
    }
    if(topic==='terrain'){
      supported(!terrainRefs.coast&&!terrainRefs.etopo&&!terrainJob)
      const config=terrainExperiment.read()
      // An edited form may not describe the grid currently being displayed.
      supported(!surfaceData||Object.keys(config).every(k=>config[k]===surfaceData.settings[k]))
      return {options:{mesh:!!surfaceData,config},files:[]}
    }
    if(topic==='catalog'){
      supported(catalogSource!=='loaded')
      const query=readQuery({...queryValues})
      // Preserve an untouched directory's empty query in the exported provenance.
      for(const k in query)if(!Object.hasOwn(queryValues,k)&&query[k]===(k==='limit'?'100':''))delete query[k]
      const options={src:catalogSource,view:catalogView,mode:catalogMode,query,ran:!!indexData}
      const opts=checkQuery(options),last=catalogRequests.get(indexData)
      if(indexData)supported(last?.src===catalogSource&&Object.keys(opts).length===Object.keys(last.opts).length&&
        Object.keys(opts).every(k=>opts[k]===last.opts[k]))
      return {options,files:[]}
    }
    if(topic==='regional')return {options:Regional.capture(),files:[]}
    if(topic==='propagation')return {options:OceanPath.capture(),files:[]}
    if(topic==='study'){
      const action=!jobOutput?null:jobOutput.args?.options?'front':'run'
      const options={kind:studyKind,inputs:readStudy({}),action,format:jobOutput?.snapshot?studyFormat:'results'}
      if(studyKind==='transect'){
        const line=Transect.current()
        options.cursor=line?[line.active,line.depth]:null
      }
      supported(studyKind!=='compare'&&options.inputs.studySrc!=='loaded'&&!jobOutput?.args?.replayed)
      checkStudy(options,currentData)
      // Never pair a previous result with edits that have not been run yet.
      if(action)supported(JSON.stringify(jobOutput.args)===JSON.stringify(studyRequest(studyKind,options.inputs,action)))
      return {options,files:[]}
    }
    return {options:null,files:[]}
  }
  async function stage(id,o,files,batchFiles,data,selected,index,studyFiles){
    check(Array.isArray(files))
    if(id==='variable'){
      shape(o,['file','name','unit','row'])
      const custom=o.file==='custom'
      check(files.length===(custom?1:0)&&text(o.name,1024)&&Number.isSafeInteger(o.row)&&o.row>=0)
      check(['','K','degree_Celsius','Pa','dbar','m','km'].includes(o.unit))
      check(custom||!data.localCast&&typeof o.file==='string'&&/^(0|[1-9]\d?)$/.test(o.file)&&+o.file<data.names.length)
      const file=custom?files[0]:batchFiles[+o.file]
      check(file instanceof File&&file.size>0&&file.size<=67108864)
      const result=await decodeVariable(file,o.name,o.unit)
      check(result&&!result.error&&(o.name?
        result.values&&result.name===o.name&&o.row<(result.shape.length===2?result.shape[0]:1):
        result.kind==='signature'&&!o.row))
      result.fileName=file.name
      // Older signature-only saves could contain an unused display unit.
      return {settings:{...o,unit:o.name?o.unit:''},result,file:custom?file:null}
    }
    if(id==='series'&&o!==null){
      shape(o,['type','group'])
      check(text(o.type)&&formats.some(([k])=>k===o.type)&&seriesHint(o.type)&&text(o.group))
      check(files.length>=1&&files.length<=8&&files.every(f=>f instanceof File&&f.size&&f.size<=8388608))
      const rows=await ask('series',{series:o.type,files})
      const output={rows,type:o.type,group:o.group,files}
      check(rows.length&&(seriesOptions(output)?.value??'all')===o.group)
      return output
    }
    check(!files.length)
    if(id==='terrain'){
      shape(o,['mesh','config'])
      const c=o.config
      shape(c,['altitude','bearing','depth'])
      check(typeof o.mesh==='boolean'&&within(c.altitude,50,3000)&&within(c.bearing,0,360)&&within(c.depth,0,12000))
      return {config:c,surface:o.mesh?await terrainExperiment.prepare(selected,c):null}
    }
    if(id==='catalog'){
      shape(o,['src','view','mode','query','ran'])
      const opts=checkQuery(o)
      if(o.ran&&o.src==='current'&&!data.localCast&&!data.localIndex)check(index instanceof Blob)
      const rows=o.ran?await catalogRows(opts,o.src,data,index):null
      return {...o,opts,rows}
    }
    if(id==='regional'){
      shape(o,['field','pressure','start','end','from','to'])
      return Regional.prepare(o)
    }
    if(id==='propagation'){
      shape(o,['surveyLine','fileOrder','source','angle','range'])
      check(text(o.surveyLine)&&text(o.fileOrder,512))
      if(o.surveyLine==='custom'){
        check(/^[0-9, ]+$/.test(o.fileOrder)&&Array.isArray(studyFiles)&&studyFiles.length===data.names.length)
      }else check(!o.fileOrder)
      return OceanPath.prepare(o,data,studyFiles)
    }
    if(id==='study'){
      shape(o,['kind','inputs','action','format',...(o.kind==='transect'?['cursor']:[])])
      checkStudy(o,data)
      if(!o.action)return {...o,study:null}
      // Use the verified, converted Argo inputs (original HDF files are for the variable reader).
      if(o.kind!=='transect'||o.inputs.surveyLine==='custom')check(Array.isArray(studyFiles)&&studyFiles.length===data.names.length&&
        studyFiles.every(f=>f instanceof Blob&&f.size&&f.size<=16777216)&&
        studyFiles.reduce((n,f)=>n+f.size,0)<=67108864)
      const study=await computeStudy(o.kind,o.inputs,o.action,studyFiles,data.builtin===true)
      check(study.rows?.length&&(o.kind==='batch'||o.kind==='transect'||study.snapshot))
      if(o.kind==='transect'){
        const r=Transect.model(study)
        ;[r.active,r.depth]=o.cursor
      }
      return {...o,study}
    }
    check(o===null)
    return null
  }
  function applyDataView(id,p){
    if(id==='regional')Regional.set(p)
    else if(id==='propagation')OceanPath.set(p)
    else if(id==='variable'){
      cfSettings=p.settings;cfData=p.result;variableFile=p.file
    }else if(id==='series')seriesOutput=p
    else if(id==='terrain'){
      terrainRefs={coast:null,etopo:null};terrainJob=null;surfaceData=p.surface
      terrainExperiment.apply(p.config)
    }else if(id==='catalog'){
      catalogSource=p.src;catalogView=p.view;catalogMode=p.mode;queryValues=p.query
      indexData=catalogTrack=null
      if(p.rows)setCatalogRows(p.rows,p.src,p.opts)
    }else if(id==='study'){
      studyKind=p.kind;studyFormat=p.format;studyInputs=p.inputs;jobOutput=p.study
    }
  }
  function backupDataView(){
    const state={indexData,catalogTrack,catalogSource,catalogView,catalogMode,queryValues,
      variableFile,cfData,cfSettings,seriesOutput,terrainRefs,terrainJob,surfaceData,studyInputs,studyFormat,studyKind,jobOutput}
    const config=terrainExperiment.current(),path=OceanPath.backup(),regional=Regional.capture()
    return ()=>{
      OceanPath.set(path)
      Regional.set(regional)
      ;({indexData,catalogTrack,catalogSource,catalogView,catalogMode,queryValues,
        variableFile,cfData,cfSettings,seriesOutput,terrainRefs,terrainJob,surfaceData,studyInputs,studyFormat,studyKind,jobOutput}=state)
      terrainExperiment.apply(config)
    }
  }
  async function prepareDataView(...args){
    try{return await stage(...args)}
    catch(e){throw Error(e.message==='invalid'?'invalid':'input')}
  }
  return {captureDataView,prepareDataView,applyDataView,backupDataView}
})()
