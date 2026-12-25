// This file shares the data panel's lexical scope. All numeric geometry goes to
// the local MoonBit worker through ask('surface', ...) and checkTerrain.
;(function(){
  'use strict'
  const R=6371000, DEG=Math.PI/180
  const tileId=t=>t.level+'/'+t.x+'/'+t.y
  const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
  let settings={altitude:320,bearing:90,depth:100}
  const active={terrain:0,mesh:0}
  function terrainControls(){
    const files=[terrainRefs.coast,terrainRefs.etopo].filter(Boolean)
    const details=files.length?files.map(f=>f.name).join(' · '):'可通过顶部导入海岸线或 ETOPO1 采样。'
    return inp('terrainAltitude','视点高度 · km',settings.altitude)+
      inp('terrainBearing','剖切方位角 · °',settings.bearing)+
      inp('terrainDepth','投影深度 · m',settings.depth)+
      '<div class="stack">'+btn('mesh','计算球面网格','box')+'</div>'+
      '<p class="hint" style="overflow-wrap:anywhere">'+esc(details)+'</p>'+
      '<div class="stack">'+btn('terrain','核查文件定位','pin')+'</div>'
  }

  function readNumber(id,label,min,max){
    const raw=el(id).value.trim()
    const n=Number(raw)
    if(!raw||!Number.isFinite(n)||n<min||n>max) throw Error(label+'范围为 '+min+'–'+max+'。')
    return n
  }

  function axes({lon,lat},altitude,bearing){
    const x=lon*DEG,y=lat*DEG,b=bearing*DEG,c=Math.cos(y),s=Math.sin(y)
    const radial=[c*Math.cos(x),c*Math.sin(x),s]
    const east=[-Math.sin(x),Math.cos(x),0],north=[-s*Math.cos(x),-s*Math.sin(x),c]
    const along=north.map((v,i)=>Math.cos(b)*v+Math.sin(b)*east[i])
    const normal=north.map((v,i)=>Math.sin(b)*v-Math.cos(b)*east[i])
    const ray={origin_m:radial.map(v=>v*(R+1000*altitude)),direction:radial.map(v=>-v)}
    return {ray,north,along,normal,radial}
  }
  async function surfaceOp(request){
    const result=await ask('surface',{request})
    if(!result||result.kind!==request.op) throw Error('地形引擎未返回有效的 '+request.op+' 结果。')
    return result
  }
  // The 4096 x 2048 preview DEM is already quantized. Preserve its samples,
  // including a single physical vertex per pole and the antimeridian seam.
  function heights({level,x,y},n){
    const span=90/2**level
    return Array.from({length:n*n},(_,k)=>{
      const lat=(y+Math.floor(k/n)/(n-1))*span-90
      const lon=(x+(k%n)/(n-1))*span-180
      return bathy(Math.abs(lat)===90?0:lon,lat)
    })
  }
  // Sample a second, independent profile on the same great circle. Never
  // substitute the display mesh for the local model or bridge the tile edge.
  function localSection(g,bearing){
    if(!g)return null
    const step=Math.min(52/(g.w-1),44.8/(g.h-1)),limit=Math.ceil(35/step)
    const points=[],coordinates=[]
    for(let i=-limit;i<=limit;i++){
      const distance=i*step,{eastKm,northKm}=GeoFrame.along(bearing,distance)
      const depth=GeoFrame.depth(g,eastKm,northKm)
      if(depth===null)continue
      points.push([distance,-depth])
      coordinates.push(GeoFrame.position(g.lon,g.lat,eastKm,northKm))
    }
    return {source:g.source,sha256:g.sha256,datum:'EGM2008',bearing,stepKm:step,
      columns:['distanceKm','elevationM'],interpolation:'bilinear',points,coordinates}
  }
  async function joinedSurface(st,config,live){
    const {altitude,bearing,depth}=config
    const {ray,north,normal,along,radial}=axes(st,altitude,bearing)
    const view={op:'view',...ray,up:north,width:1280,height:720,fov_y_deg:55,
      tile_px:180,max_level:12,max_tiles:40,max_checks:2048}
    const [selection,sphere]=await Promise.all([surfaceOp(view),surfaceOp({op:'sphere',...ray})])
    if(!live())return
    // Materialize only the actual scheduled tiles from the embedded DEM.
    const n=9,grids=new Map(),frames=[]
    const plan={op:'schedule',view,capacity:96,max_loads:24,max_pending:24,pending:[],resident:[]}
    let frame
    for(let i=0;i<8;i++){
      frame=await surfaceOp(plan)
      if(!live())return
      frames.push(frame)
      if(frame.exact===frame.coverage.length)break
      if(!frame.load.length)throw Error('无法加载全部可见网格。')
      for(const t of frame.evict)grids.delete(tileId(t))
      for(const t of frame.load){
        const heights_m=heights(t,n)
        // Scalar at a constant depth is the modeled remaining water column.
        grids.set(tileId(t),{...t,heights_m,values:[heights_m.map(z=>-z-depth)]})
      }
      plan.resident=[...frame.load,...frame.keep]
    }
    if(!frame.coverage.length||frame.exact!==frame.coverage.length)throw Error('当前视野缺少可用的球面网格。')
    const data={n,depths_m:[depth],coverage:frame.coverage,
      grids:frame.coverage.map(row=>grids.get(tileId(row.source)))}
    const focus=selection.tiles.find(t=>{
      const span=90/2**t.level
      return Math.floor((st.lon+180)/span)%(4*2**t.level)===t.x &&
        Math.min(2*2**t.level-1,Math.floor((st.lat+90)/span))===t.y
    })
    const tile=await surfaceOp({op:'tile',lon:st.lon,lat:st.lat,level:focus?.level??6})
    if(!live())return
    const [mesh,patch,probe,slice]=await Promise.all([
      surfaceOp({op:'mesh',...tile.tile,n,heights_m:heights(tile.tile,n),stitch:focus?.stitch||[],...ray}),
      surfaceOp({op:'patch',...data,origin_m:ray.origin_m}),
      surfaceOp({op:'probe',...data,...ray}),
      surfaceOp({op:'slice',...data,normal,offset_m:0})
    ])
    // Keep genuine gaps as separate polylines instead of drawing through them.
    const points=slice.terrain.points.map(p=>[
      R/1000*Math.atan2(dot(p.point_m,along),dot(p.point_m,radial)),p.value
    ])
    const edges=slice.terrain.segments.map(([a,b])=>points[a][0]<=points[b][0]?[a,b]:[b,a])
      .sort((a,b)=>points[a[0]][0]-points[b[0]][0])
    const lines=[]
    let previous=-1
    for(const [i,j] of edges){
      if(i!==previous)lines.push([points[i]])
      lines.at(-1).push(points[j])
      previous=j
    }
    return {...mesh,settings:{...config,n,source:'NOAA ETOPO1 · 4096 × 2048',
      layerValue:'water column below projection depth (m)',distanceAxis:'km along bearing from station'},
      tile,sphere,view,selection,frames,patch,probe,slice,lines,localSection:localSection(localMap(st),bearing)}
  }

  async function checkedFile(st,live){
    const {coast,etopo}=terrainRefs
    const payload={wmo:st.id,cycle:st.cycle,direction:st.direction}
    if(coast)payload.coast=coast
    if(etopo)payload.etopo=etopo
    let rows
    try{rows=await ask('terrain',payload)}catch(e){
      if(/etopo|samples/i.test(e.message))throw Error('请核对 ETOPO1 十点采样的位置、分辨率与中心值。')
      if(/shape|polyline|coast/i.test(e.message))throw Error('海岸线需要经纬度坐标的二维折线 .shp。')
      throw e
    }
    if(!live())return
    const record=rows[0]
    if(!record||String(record.wmo)!==String(st.id)||record.cycle!==st.cycle||
       (coast&&!record.coast)||(etopo&&!record.etopo1))throw Error('请检查当前站点和参考文件。')
    if(etopo){
      const response=JSON.parse(await etopo.text())
      if(!live())return
      record.etopo_mesh=await surfaceOp({op:'etopo',lon:record.lon,lat:record.lat,response,...axes(st,20,0).ray})
    }
    return rows
  }

  function readTerrainSettings(){
    return {
      altitude:readNumber('terrainAltitude','视点高度（km）',50,3000),
      bearing:readNumber('terrainBearing','方位角（°）',0,360),
      depth:readNumber('terrainDepth','投影深度（m）',0,12000)
    }
  }
  async function runTerrainTool(action){
    if(action!=='mesh'&&action!=='terrain')throw Error('未知地形操作。')
    const st=station,token=++active[action],{coast,etopo}=terrainRefs
    const live=()=>station===st&&active[action]===token&&
      (action==='mesh'||(coast===terrainRefs.coast&&etopo===terrainRefs.etopo))
    if(action==='terrain'){
      const rows=await checkedFile(st,live)
      if(!live())return
      terrainJob=rows
      notify('已核查 '+st.id+' 的定位和观测深度')
    }else{
      const config=readTerrainSettings()
      const result=await joinedSurface(st,config,live)
      if(!live())return
      settings=config
      surfaceData=result
      notify('已拼接 '+result.patch.tiles.length+' 块地形，共 '+result.patch.terrain.triangles.length+' 个三角面')
    }
  }

  function enhanceTerrainResult(out){
    const job=terrainJob?.[0],m=surfaceData
    if(!m?.patch&&!job)return out
    const rows=[]
    const add=(label,value,unit='')=>rows.push([label,value,unit])
    const number=(label,value,unit='m')=>{if(Number.isFinite(value))add(label,fmt(value,1),unit)}
    if(job){
      const e=job.etopo1
      if(e){
        const status={above_all_nine:'九格均更深',check:'需复核',dry:'九格均为陆地',mixed:'海陆混合',no_valid_profile:'缺有效层'}
        add('九格核查',status[e.status]||e.status)
        number('九格最浅处余量',e.margin_m)
        number('最近格水深',e.nearest_m)
        sourceText+=' 九格余量按最浅水深减去最深观测计算，仅供复核。'
      }
      if(job.coast)number('距所给海岸线',job.coast.distance_km,'km')
      add('定位质量码',job.position_qc)
      add('合格观测层',job.levels,'层')
      number('文件最深观测',job.deepest_m)
      if(job.coast)add('海岸线段',job.coast.segments,'段')
      if(e){
        add('水下格点',e.wet_cells+'/9')
        number('九格最浅水深',e.min_m)
        number('九格最深水深',e.max_m)
      }
    }
    if(m?.patch){
      const {patch,selection,probe,settings:s}=m
      const levels=selection.tiles.map(t=>t.level)
      const lo=Math.min(...levels),hi=Math.max(...levels)
      add('可见地形块',patch.tiles.length,'块')
      add('网格层级',lo===hi?String(lo):lo+'–'+hi)
      add('拼接三角面',patch.terrain.triangles.length,'面')
      const layer=probe.layers[0]
      if(layer.hit)number(s.depth+' m 以下水柱',layer.hit.value)
      else add(s.depth+' m 水层','无交点')
      number('站位插值高程',probe.terrain?.value)
      add('公共网格顶点',patch.terrain.values.length,'个')
      add('跨级拆边',patch.splits,'次')
      add('定深投影面',patch.layers[0].triangles.length,'面')
      add('剖切线段',m.slice.terrain.segments.length,'段')
      if(m.lines.length){
        const series=m.lines.map(points=>({name:'ETOPO1',points}))
        if(m.localSection)series.push({name:'ETOPO 2022',localBed:true,points:m.localSection.points})
        out.charts.unshift({title:'球面剖切 · '+s.bearing+'°',xUnit:'距站 km',yUnit:'高程 m',bearing:s.bearing,series})
      }
      sourceText+=m.localSection?' 剖切图沿所选方位角为正。ETOPO1 为全球粗网格，ETOPO 2022 为局部插值。高程向上为正。':
        ' 剖切沿所选方位角为正，采用全球 ETOPO1 降采样高程。'
      out.download.params=s
    }
    out.metrics=[...rows,...out.metrics.filter(([k])=>k!=='网格顶点'&&k!=='定位核查')]
    return out
  }
  const terrainExperiment={
    read:readTerrainSettings,
    current:()=>settings,
    prepare:(st,config)=>joinedSurface(st,config,()=>true),
    apply(config){active.mesh++;active.terrain++;settings=config}
  }
  Object.assign(globalThis,{terrainControls,runTerrainTool,enhanceTerrainResult,terrainExperiment})
})();
