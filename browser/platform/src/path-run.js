// Compare equal launch conditions on the same topographic boundary.
// Carry only the finest paths back to the UI, with smaller step audits.
function comparePaths({casts,bed,source,angle,range,slope}){
  const input={casts,bed,source,angle,range}
  function run(uniform){
    const steps=slope?[40,20,10]:[200,100,50],audit=[]
    let path
    for(const step of steps){
      const boundary=uniform&&slope?[[0,bed[0][1]],[range,bed[0][1]]]:bed
      path=Propagation.trace({...input,bed:boundary,step,uniform})
      const [x,z]=path.points.at(-1)||[null,null]
      audit.push({step_m:step,stop:path.stop,x_m:x,z_m:z,time_s:path.times.at(-1)??null,
        length_m:path.length,events:path.events.map(e=>e.kind)})
    }
    const same=audit.every(r=>r.stop==='range'&&r.events.join()===audit[2].events.join())
    const diff=(a,b)=>same?{time_ms:1000*Math.abs(b.time_s-a.time_s),depth_m:Math.abs(b.z_m-a.z_m)}:null
    return {...path,audit,coarse_delta:diff(audit[0],audit[1]),fine_delta:diff(audit[1],audit[2])}
  }
  const variable=run(false),reference=run(true)
  const t=variable.stop==='range'?variable.times.at(-1):null
  const u=reference?.stop==='range'?reference.times.at(-1):null
  return {variable,reference,comparison:{
    time_delta_s:t!==null&&u!==null?t-u:null,
    depth_delta_m:t!==null&&u!==null?variable.points.at(-1)[1]-reference.points.at(-1)[1]:null,
    constant_1500_bias_m:t!==null?1500*t-range:null,
    reference_speed_bias_m:t!==null&&u>0?range*(t/u-1):null
  }}
}
