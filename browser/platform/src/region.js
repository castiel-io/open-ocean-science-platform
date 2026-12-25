// Only public, fixed station grids have a context tile. A pending request
// never touches the GL state: bind only the current station during render.
let regionReady=false
const Region=(()=>{
  const cache=new WeakMap()
  let textureId,bound,index
  function init(){
    textureId=texture(9,1,1,new Uint8Array(1))
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
  }
  async function load(tile,key){
    try{
      const value=(index??=JSON.parse(document.getElementById('regions').textContent))[key]
      let bytes
      if(/^[0-9a-f]{64}$/.test(value)){
        const response=await fetch('./region-'+value+'.bin',{credentials:'omit'})
        if(!response.ok)throw Error('tile')
        bytes=new Uint8Array(await response.arrayBuffer())
        const sum=new Uint8Array(await crypto.subtle.digest('SHA-256',bytes))
        if(Array.from(sum,n=>n.toString(16).padStart(2,'0')).join('')!==value)throw Error('digest')
      }else bytes=Uint8Array.from(atob(value),c=>c.charCodeAt(0))
      if(bytes.length!==97*97*2)throw Error('size')
      cache.set(tile,bytes)
    }catch{
      // Use the global grid if offline. Retry on the next approach.
      cache.set(tile,false)
    }
    if(tile===reliefMap)redraw()
  }
  function bind(tile){
    if(!tile||!viewingBed()||radius<12||dig>=.39){
      if(tile&&cache.get(tile)===false)cache.delete(tile)
      return false
    }
    if(bound===tile)return true
    if(!tile.area&&!cache.has(tile)){
      cache.set(tile,null)
      const p=topic==='regional'?Regional.anchor():result?.propagation?.sites[0]||result?.transect?.sites[result.transect.active]||station
      load(tile,p.id+'/'+p.cycle)
    }
    const bytes=tile.area||cache.get(tile)
    if(!bytes)return false
    const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.length)
    const z=new Float32Array(97*97)
    for(let i=0;i<z.length;i++)z[i]=view.getInt16(i*2,true)
    gl.activeTexture(gl.TEXTURE9)
    gl.bindTexture(gl.TEXTURE_2D,textureId)
    gl.texImage2D(gl.TEXTURE_2D,0,gl.R32F,97,97,0,gl.RED,gl.FLOAT,z)
    gl.activeTexture(gl.TEXTURE0)
    bound=tile
    return true
  }
  return {init,bind}
})()
