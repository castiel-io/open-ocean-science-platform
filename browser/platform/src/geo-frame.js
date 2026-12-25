// Local axes match shell() and the ETOPO sampling frame. X points east,
// Y out of the Earth and Z south. Positive northing therefore decreases Z.
const GeoFrame=(()=>{
  const radiusKm=6371,rad=Math.PI/180
  function longitude(degrees){
    const x=degrees%360
    return x>=180?x-360:x< -180?x+360:x
  }
  // The renderer keeps the anchor latitude in radians. Geographic records
  // and both coordinates in the distance helpers use decimal degrees.
  function normal(p,siteLon,siteLat){
    const d=longitude(p.lon-siteLon)*rad,lat=p.lat*rad
    const cos=Math.cos(lat),y=Math.sin(lat),z=Math.cos(d)*cos
    const s=Math.sin(siteLat),c=Math.cos(siteLat)
    return [Math.sin(d)*cos,s*y+c*z,s*z-c*y]
  }
  function coordinates(siteLon,x,y,z){
    const h=Math.hypot(x,z)
    // Longitude is undefined at either pole. Keep the anchor meridian.
    const d=h<1e-14?0:Math.atan2(x,z)/rad
    return {lon:longitude(siteLon+d),lat:Math.atan2(y,h)/rad}
  }
  function geographic(siteLon,siteLat,x,v,w){
    const s=Math.sin(siteLat),c=Math.cos(siteLat)
    return coordinates(siteLon,x,s*v-c*w,c*v+s*w)
  }
  function position(lon,lat,eastKm,northKm){
    const a=eastKm/radiusKm,b=lat*rad+northKm/radiusKm,c=Math.cos(a)
    return coordinates(lon,Math.sin(a),c*Math.sin(b),c*Math.cos(b))
  }
  function offsets([x,v,w]){
    return {eastKm:radiusKm*Math.atan2(x,Math.hypot(v,w)),northKm:radiusKm*Math.atan2(-w,v)}
  }
  function local(lon,lat,p){return offsets(normal(p,lon,lat*rad))}
  function along(bearing,distanceKm){
    const b=bearing*rad,d=distanceKm/radiusKm
    return offsets([Math.sin(d)*Math.sin(b),Math.cos(d),-Math.sin(d)*Math.cos(b)])
  }
  // Bilinear sampling in the same north-first grid used by the shader.
  function depth(g,eastKm,northKm){
    if(Math.abs(eastKm)>26||Math.abs(northKm)>22.4)return null
    const x=(eastKm/52+.5)*(g.w-1),y=(.5-northKm/44.8)*(g.h-1)
    const i=Math.min(g.w-2,Math.floor(x)),j=Math.min(g.h-2,Math.floor(y))
    const row=k=>g.z[k]+(x-i)*(g.z[k+1]-g.z[k])
    const a=row(j*g.w+i),b=row((j+1)*g.w+i)
    return a+(y-j)*(b-a)
  }
  return {radiusKm,longitude,normal,geographic,position,local,along,depth}
})()
