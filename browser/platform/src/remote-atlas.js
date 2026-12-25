// Only these pinned public tables may be fetched. Local file contents, names
// and coordinates never participate in a request or a cache key.
async function remoteAtlas(entries){
  let cache
  try{cache=await caches.open('tethys-gsw-v1')}catch{}
  async function table({url,fallback,sha256}){
    async function validated(response){
      if(!response?.ok||+response.headers.get('Content-Length')>16777216)return
      const bytes=await response.arrayBuffer()
      if(bytes.byteLength>16777216)return
      const sum=new Uint8Array(await crypto.subtle.digest('SHA-256',bytes))
      if(Array.from(sum,n=>n.toString(16).padStart(2,'0')).join('')===sha256)return new Blob([bytes])
    }
    try{
      const stored=await validated(await cache?.match(url))
      if(stored)return stored
    }catch{}
    // An unavailable raw file can still be fetched from the same commit
    // via the GitHub contents API. Both paths require the identical digest.
    for(const endpoint of [url,fallback,url]){
      try{
        const response=await fetch(endpoint,{
          headers:endpoint===fallback?{Accept:'application/vnd.github.raw+json'}:{},
          credentials:'omit',referrerPolicy:'no-referrer',cache:'no-store',
          redirect:'error',signal:AbortSignal.timeout(15000)})
        const blob=await validated(response)
        if(blob){
          try{await cache?.put(url,new Response(blob))}catch{}
          return blob
        }
      }catch{}
      if(endpoint===fallback)await new Promise(done=>setTimeout(done,700))
    }
    throw Error('无法获取或校验 GSW-C 数表，请检查网络后重试。内置剖面仍可使用。')
  }
  const [grid,boundaries]=await Promise.all([table(entries.grid),table(entries.boundaries)])
  return {grid,boundaries}
}
