async () => {
 suspendSurface()
 const ext=gl.getExtension('EXT_disjoint_timer_query_webgl2')
 const time=[],gpu=[],pending=[],wait=()=>new Promise(r=>requestAnimationFrame(r))
 const stats=a=>{
   a.sort((x,y)=>x-y)
   return {n:a.length,median:a[a.length>>1],p95:a[Math.floor(a.length*.95)],mean:a.reduce((s,x)=>s+x,0)/a.length}
 }
 let start=performance.now(),last=0
 for(let i=-20;i<=120;i++){
   const t=await wait()
   yaw=.55*Math.sin(i/17)
   pitch=.65+.22*Math.cos(i/25)
   const q=ext?gl.createQuery():null
   if(ext)gl.beginQuery(ext.TIME_ELAPSED_EXT,q)
   render()
   if(ext){gl.endQuery(ext.TIME_ELAPSED_EXT);pending.push([q,i])}
   if(i===0)start=t
   if(i>0)time.push(t-last)
   last=t
 }
 for(let i=0;i<10&&pending.length;i++){
   await wait()
   while(pending.length&&gl.getQueryParameter(pending[0][0],gl.QUERY_RESULT_AVAILABLE)){
     const [q,idx]=pending.shift()
     if(idx>0)gpu.push(gl.getQueryParameter(q,gl.QUERY_RESULT)/1e6)
     gl.deleteQuery(q)
   }
 }
 schedule()
 return {fps:120000/(last-start),frame:stats(time),gpu:stats(gpu),disjoint:ext?gl.getParameter(ext.GPU_DISJOINT_EXT):null,webgl:gl.getError(),pixels:[canvas.width,canvas.height],samples:gl.getParameter(gl.SAMPLES)}
}
