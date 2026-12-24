/* NOAA NCEI ETOPO 2022 v1. Depths in metres, north first, west first. See SOURCES.md. */
;(function(){
  "use strict";
  const patches=/*PACK*/;
  const littleEndian=new Uint8Array(new Uint16Array([1]).buffer)[0]===1;
  for(const tile of Object.values(patches)){
    // The globe uses only coordinates. Decode a single grid on first local use.
    let encoded=tile.z;
    Object.defineProperty(tile,'z',{enumerable:true,configurable:true,get(){
      const bytes=Uint8Array.fromBase64?Uint8Array.fromBase64(encoded):Uint8Array.from(atob(encoded),c=>c.charCodeAt(0));
      if(bytes.byteLength!==tile.w*tile.h*4) throw Error("Invalid relief tile");
      const depths=new Float32Array(bytes.buffer,bytes.byteOffset,tile.w*tile.h);
      if(!littleEndian){
        const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
        for(let i=0;i<depths.length;i++)depths[i]=view.getFloat32(i*4,true);
      }
      encoded=null;
      Object.defineProperty(tile,'z',{value:depths,enumerable:true});
      return depths;
    }});
  }
  globalThis.StationRelief=patches;
})();
