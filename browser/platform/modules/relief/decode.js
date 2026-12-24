/* NOAA NCEI ETOPO 2022 v1. Depths in metres, north first, west first. See SOURCES.md. */
;(function(){
  "use strict";
  const patches=/*PACK*/;
  for(const tile of Object.values(patches)){
    const bytes=Uint8Array.from(atob(tile.z),c=>c.charCodeAt(0));
    if(bytes.byteLength!==tile.w*tile.h*4) throw Error("Invalid relief tile");
    const view=new DataView(bytes.buffer);
    tile.z=Array.from({length:tile.w*tile.h},(_,i)=>view.getFloat32(i*4,true));
  }
  globalThis.StationRelief=patches;
})();
