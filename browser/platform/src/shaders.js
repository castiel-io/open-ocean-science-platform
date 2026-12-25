// All view-space geometry uses one globe radius and the same cut boundary.
const common = `#version 300 es
precision highp float;
precision highp sampler2D;
uniform mat3 rot;
uniform vec3 offset;
uniform vec2 site,waveSettings,flags;
uniform vec3 bedCursor;
uniform vec3 traceAnim,modeBand;
uniform vec4 seabed; // mode (0 demo, 1 regional relief, 2 flat), min, max, model depth
uniform vec3 profileView; // 0 illustrative, 1 observed, 2 side by side, and illuminated depth
uniform vec2 receiver;
uniform float playhead;
uniform vec2 tip;
uniform float dig, seaTime;
uniform vec2 extent;
uniform vec2 shift;
uniform vec2 screen;
uniform sampler2D noiseMap, earth, waves, layers, bed, shadeBed, survey, observed;
// Read metre samples at grid nodes without requiring float texture filtering.
float gridSample(sampler2D tex,vec2 uv){
 ivec2 last=textureSize(tex,0)-1;
 vec2 p=clamp(uv,0.,1.)*vec2(last);
 ivec2 a=ivec2(p),b=min(a+1,last);
 vec2 f=p-vec2(a);
 float nw=texelFetch(tex,a,0).r,ne=texelFetch(tex,ivec2(b.x,a.y),0).r;
 float sw=texelFetch(tex,ivec2(a.x,b.y),0).r,se=texelFetch(tex,b,0).r;
 return mix(mix(nw,ne,f.x),mix(sw,se,f.x),f.y);
}
float surveyZ(vec2 uv){return gridSample(survey,uv);}
float relief(vec2 p){return dot(textureLod(bed,p,0.).rg,vec2(1.,1./255.));}
// One unit = 20 km at the end of the flight. W & FRONT are half-angles.
uniform float R;
const float PI=3.14159265, CAMERA=6.8;
const float DEPTH=1.20;
const vec3 deepWater=vec3(.003,.047,.10);
#define W (1.30/R)
#define FRONT (1.12/R)
#define CY (-R)
const vec3 pivot=vec3(0.);
float rimAngle(float theta){return -FRONT;}
vec3 shell(float theta,float angle,float radius){
 return vec3(sin(theta),cos(angle)*cos(theta),sin(angle)*cos(theta))*radius+vec3(0.,CY,0.);
}
vec3 floorPoint(vec2 uv){
 float theta=(uv.x*2.-1.)*W;
 float a=mix(rimAngle(theta),FRONT,uv.y);
 float dz=seabed.x==3.?surveyZ(vec2(clamp((uv.x-.05009615)/.89980769,0.,1.),.5))*.00025:
          seabed.x==1.?surveyZ(uv)*profileView.z*.00025:
          seabed.x==2.?seabed.w*.00025:1.0715-.36*(relief(uv)-.25);
 return shell(theta,a,R-dig*dz);
}
// The surface mesh, opaque cap and three exposed water edges must sample
// exactly the same displacement. x = elevation, yz = horizontal derivatives.
// Wave sizes and rates are visual cues, independent of the measured profile.
vec3 waveMode(vec2 p,vec2 cell,vec2 k,float amp,float phase){
 // Fade the second harmonic first, then the fundamental before a mesh
 // interval spans half a wavelength. Use the same weights for height and slope.
 vec2 stepPhase=abs(k)*cell;
 float span=max(stepPhase.x,stepPhase.y);
 float sharp=.12*(1.-smoothstep(.65,1.55,span));
 amp*=1.-smoothstep(1.20,3.10,span);
 float a=dot(k,p)+phase-.165*sqrt(length(k))*seaTime;
 float s=sin(a);
 return amp*vec3(s+sharp*(s*s-.5),k*cos(a)*(1.+2.*sharp*s));
}
vec3 waveAt(vec3 n,vec2 cell,vec2 edge){
 if(R<35.||waveSettings.x==0.)return vec3(0.);
 float frequency=318.55/waveSettings.y;
 vec2 p=n.xz*318.55/waveSettings.y;
 // Bend long crests on the outer patches. The displacement and its
 // derivative vanish at the cut, preserving the original profile boundary.
 float t=min(dot(edge,edge),1.);
 float weight=t*(2.-t);
 const vec2 a=vec2(3.4,-1.7),b=vec2(-6.1,-2.3);
 vec2 phase=vec2(dot(a,p),dot(b,p))+vec2(.12,-.17)*seaTime;
 const vec2 bend=vec2(.085,.037);
 float offsetY=dot(bend,sin(phase));
 p.y+=weight*offsetY;
 vec2 d=bend*cos(phase);
 vec2 gradient=weight*(a*d.x+b*d.y)+4.*(1.-t)*edge*(R/frequency)*offsetY;
 cell*=frequency;
 cell.y+=dot(abs(gradient),cell);
 vec3 h=waveMode(p,cell,vec2( 4.3,12.8),.00265,1.26)
       +waveMode(p,cell,vec2(-2.9,17.7),.00188,4.30)
       +waveMode(p,cell,vec2(10.1,18.2),.00155,2.66)
       +waveMode(p,cell,vec2(-16.8,9.8),.00110,2.28)
       +waveMode(p,cell,vec2( 5.2,30.7),.00085,5.61)
       +waveMode(p,cell,vec2(-11.7,37.1),.00061,3.51)
       +waveMode(p,cell,vec2(22.8,32.6),.00048,1.81);
 h.yz+=h.z*gradient;
 return h*waveSettings.x*smoothstep(35.,145.,R);
}
vec3 waveAt(vec3 n){return waveAt(n,vec2(0.),vec2(0.));}
vec3 camera(vec3 p){return rot*(p-pivot)+offset;}
vec4 project(vec3 p){
 vec3 v=camera(p);float w=1.-v.z/CAMERA;
 // Keep the near horizon in the depth range even at grazing angles.
 return vec4((v.xy+shift*w)/extent,-v.z*.026,w);
}
float noise(vec2 p){
 vec2 i=floor(p),u=fract(p);
 return textureLod(noiseMap,(i+u*u*(3.-2.*u)+.5)/256.,0.).r;
}
mat2 spin=mat2(1.61,1.21,-1.21,1.61);
float fb(vec2 p){
 float f=0.,a=.5;
 for(int i=0;i<6;i++){f+=a*noise(p);p=spin*p+14.;a*=.5;}return f;
}
float sat(float v){return clamp(v,0.,1.);}
// A shared RGB gain keeps the hue intact and tapers off towards highlights.
vec3 fillLight(vec3 rgb,float strength){
 float peak=max(rgb.r,max(rgb.g,rgb.b));
 return rgb*(1.+strength*(1.-sat(peak)));
}
float sq(float v){return v*v;}
float gauss(float v){return exp(-v*v);}
`
const quad = `
out vec2 uv;
void main(){
 vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));
 uv=p;gl_Position=vec4(p*2.-1.,0.,1.);
}`
const sky = `
in vec2 uv;out vec4 color;
void main(){
 vec2 p=(uv*2.-1.)*extent-shift;
 vec3 c=camera(vec3(0.,CY,0.))-vec3(0,0,CAMERA);
 vec3 dir=normalize(vec3(p,-CAMERA));
 float d=abs(length(cross(c,dir))-R);
 float light=smoothstep(.0,.82,(p.y-c.y)/R);
 float h=smoothstep(-.35,.8,p.y);
 vec3 col=vec3(.003,.017,.046)+vec3(.003,.034,.055)*h;
 col+=vec3(.003,.08,.15)*exp(-d*5.)*h;
 col+=light*(vec3(.02,.28,.49)*exp(-d*38.)+vec3(.32,.62,.76)*exp(-d*190.));

 vec2 star=gl_FragCoord.xy/6.;
 float spark=(1.-smoothstep(7.,34.,R))*step(.985,noise(floor(star)*17.3))*exp(-55.*dot(fract(star)-.5,fract(star)-.5));
 col+=vec3(.54,.77,1.)*spark*smoothstep(.04,.41,d);
 float dawn=pow(sat(dot(normalize(p-c.xy),vec2(-.8,.6))),18.);
 col+=vec3(1.,.54,.22)*dawn*(.45*exp(-d*6.)+.95*exp(-d*52.));

 float air=1.-smoothstep(4.,14.,R);
 col+=air*vec3(.025,.18,.48)*exp(-d*13.)*(.35+.65*light);
 float localAir=smoothstep(15.,65.,R)*(1.-smoothstep(.0,3.2,d));
 col=mix(col,vec3(.15,.38,.57)+vec3(.62,.42,.27)*exp(-d*6.),localAir*.88);
 col+=.005*(noise(gl_FragCoord.xy)-.5);
 color=vec4(max(col,deepWater*dig),1.);
}`
// A periodic directional wind-wave field. Store signed slopes + crest
// height in one mipmapped texture. This is a surface BRDF input, not a current.
const bakeWaves=`
in vec2 uv;out vec4 color;
void main(){
 vec2 slope=vec2(0.);
 float height=0.;
 // Three octaves per tile. The surface resamples this field at four scales
 // with independent directions and speeds.
 for(int i=0;i<36;i++){
   float j=float(i);
   float band=floor(j/12.);
   float f=exp2(band)*4.;
   float phase=fract(sin(j*72.715+6.35)*813.27);
   float d=(fract((j+.5)*.618034)-.5)*(.90+.44*band);
   vec2 k=round(vec2(sin(d),cos(d))*f*(1.+.83*fract(j*.413)));
   float a=2.*PI*(dot(uv,k)+phase);
   float amp=.108/(1.+.16*band);
   float h=sin(a);
   slope+=normalize(k)*amp*cos(a)*(1.+.67*h);
   height+=(h+.335*h*h-.1675)*amp*exp2(-band);
 }
 color=vec4(slope*.58+.5,.5+height*.69,1.);
}`
const surfaceColumns=768,surfaceRows=384
const globeVS=`
layout(location=0)in vec2 st;
out vec3 n;out float facing;out vec2 waveSlope;
void main(){
 // Draw the north cap and the two flanks as continuous angular patches.
 float u=2.*st.x-1.;
 float angle=clamp(u*2.,-1.,1.)*W;
 float a=rimAngle(angle);
 float b=max(0.,abs(u)*2.-1.);
 float reach=min(1.570796,mix(23.,66.,smoothstep(2.,3.6,extent.y))/R);
 // Keep the same boundary vertices but resolve crests near the cut more densely.
 float concentrate=.945*smoothstep(10.,85.,R);
 float back=max(0.,1.-st.y/.375);
 float front=max(0.,(st.y-.875)*8.);
 // Differentiate the quadratic spacing on each patch. Keep zero at the
 // shared rim so the cap, walls and surface use exactly the same wave.
 const vec2 grid=vec2(${surfaceColumns}.,${surfaceRows}.);
 vec2 cell=(1.+concentrate*(2.*vec2(b,back+front)-1.))/grid;
 cell.x*=b>0. ? (reach-W)/.25 : 0.;
 cell.y*=(reach-FRONT)*(back>0. ? 1./.375 : front>0. ? 1./.125 : 0.);
 b=mix(b,b*b,concentrate);
 float theta=angle+sign(u)*b*(reach-W);
 back=mix(back,back*back,concentrate);
 front=mix(front,front*front,concentrate);
 float phi=st.y<=.375?mix(a,-reach,back):
         st.y<=.875?mix(a,FRONT,(st.y-.375)*2.):mix(FRONT,reach,front);
 n=(shell(theta,phi,R)-vec3(0.,CY,0.))/R;
 vec2 edge=sign(n.xz)*max(abs(n.xz)*R-vec2(1.30,1.12),0.);
 vec3 h=waveAt(n,cell,edge);
 h*=1.-smoothstep(3.1,12.,length(n.xz)*R);
 waveSlope=h.yz;
 vec3 p=n*R+vec3(0.,CY+h.x,0.);
 facing=dot(rot*n,normalize(vec3(0.,0.,CAMERA)-camera(p)));
 gl_Position=project(p);
}`
const globeFS=`
uniform bool oceanBed;
uniform bool hasRegion;
uniform sampler2D regionDepth;
#ifdef FULL_SPHERE
${GeoGrid.glsl}
const vec2 waveSlope=vec2(0.);
#else
in vec3 n;in float facing;in vec2 waveSlope;
#endif
out vec4 color;
vec3 oceanClose(vec3 w,float facing){
 vec2 p=w.xz*318.55;
 vec3 v=normalize(transpose(rot)*(vec3(0.,0.,CAMERA)-offset)-(w-vec3(0.,1.,0.))*R);
 // Wave slopes are stored in the local wind frame. Rotate them back into
 // the same tangent frame as the displaced surface before computing reflection.
 const mat2 wind=mat2(.9397,.342,-.342,.9397);
 const mat2 crossWind=mat2(.7934,-.6088,.6088,.7934);
 vec2 current=p-vec2(.008,.029)*seaTime;
 vec2 bend=vec2(noise(current*1.36+13.7),noise(current*.89+19.3))-.5;
 vec2 q=wind*(p+.19*bend), r=crossWind*(p-.16*bend.yx);
 float spread=max(length(dFdx(p)),length(dFdy(p)));
 float blur=max(smoothstep(3.6,13.,length(p)),smoothstep(.042,.20,spread));
 // At oblique angles a pixel spans several short ripples. Soften the
 // wind-aligned reflection and retain the crossing texture in that footprint.
 float unresolved=smoothstep(.005,.026,spread);
 float bias=.32*blur+.30*unresolved;
 vec3 swell=texture(waves,q*.69+wind*waveSlope*.104-vec2(.004,.034)*seaTime,bias).rgb-.5;
 vec3 crossSea=texture(waves,r*1.23-vec2(-.004,.052)*seaTime+.41,bias).rgb-.5;
 vec2 drift=vec2(.006,.091)*seaTime;
 vec3 chop=texture(waves,q*2.85-drift+.070*swell.xy+.060*(wind*waveSlope),bias).rgb-.5;
 vec3 ripple=texture(waves,r*6.4-vec2(.012,.130)*seaTime+.064*crossSea.xy,bias).rgb-.5;
 float gust=noise(wind*current*vec2(1.6,3.3)+.13);
 float roughness=.34+1.05*gust;
 vec2 slope=waveSlope*(1.-.46*unresolved)+(swell.xy*.154+chop.xy*(.178*roughness))*wind
                     +(crossSea.xy*(.12+.046*unresolved)+ripple.xy*(.152*roughness))*crossWind;
 slope*=1.-.62*blur;
 vec3 N=normalize(w-vec3(slope.x,0.,slope.y));
 float ndv=sat(dot(N,v));
 float fresnel=.0204+.9796*pow(1.-ndv,5.);
 vec3 reflected=reflect(-v,N);

 // Reflect the sky above the local horizon and neighbouring water below it.
 // Broaden the horizon only as individual facets become subpixel.
 float y=reflected.y;
 float horizon=pow(1.-sat(abs(y)),4.);
 vec3 sky=mix(vec3(.042,.194,.427),vec3(.32,.66,.954),horizon);
 // Conserve the horizon band's integral when its reflection falls below a pixel.
 float width=.046+.092*blur;
 float filtered=width+.069*unresolved;
 float band=gauss((y-.083)/filtered)*(width/filtered);
 sky+=vec3(.54,.48,.34)*band*(1.-blur)*smoothstep(.07,.33,facing);
 vec3 environment=mix(vec3(.047,.271,.512),sky,smoothstep(-.22,.0,y));
 float crestHeight=.82*swell.z+.59*crossSea.z+.33*chop.z;
 float crest=smoothstep(.09,.54,crestHeight);
 float lightSide=dot(slope,vec2(-.55,.84));
 float trans=smoothstep(-.18,.16,lightSide);
 vec3 body=mix(vec3(.002,.085,.175),vec3(.004,.135,.247),trans);
 // The thinner, steep faces of the crests transmit more blue-green light.
 float rim=smoothstep(.052,.188,lightSide);
 body+=vec3(.004,.088,.096)*crest*(.28+.61*gust);
 body+=vec3(.038,.196,.204)*rim*(.25+.75*crest);
 vec3 lit=body*(1.-fresnel)+environment*sqrt(fresnel);
 lit+=vec3(.02,.05,.085)*pow(1.-sat(facing),4.);
 lit=fillLight(lit,.30);
 float white=smoothstep(.36,.63,crestHeight)*smoothstep(.025,.34,ripple.z+.45*chop.z);
 lit=mix(lit,vec3(.72,.94,.99),white*.81*(.15+.85*gust)*(1.-blur));

 float d=max(abs(p.x)-1.30,-p.y-1.12);
#ifndef FULL_SPHERE
 // A low, directional sky reflection. Only facets tilted toward the
 // light brighten. Fade before the rim and the transparent foreground.
 const vec3 sunDir=normalize(vec3(-.46,.286,-.89));
 float clearWater=smoothstep(.04,.53,d)*smoothstep(.18,1.32,-p.y);
 float openSea=mix(1.,clearWater,smoothstep(0.,.08,dig));
 float path=openSea*smoothstep(70.,170.,R)*smoothstep(.91,.987,dot(reflect(-v,w),sunDir));
 if(path>0.){
   vec3 delta=reflected-sunDir;
   float miss=dot(delta,delta);
   float scatter=exp2(-112.*miss);
   float glints=exp2(-mix(970.,230.,blur)*miss);
   lit+=vec3(.16,.26,.28)*scatter*path*(1.-.72*blur);
   lit=mix(lit,vec3(1.,.993,.965),glints*path*(1.-.92*blur));
 }
#endif
 float lip=exp(-abs(d)*68.)*smoothstep(.04,.6,dig);
 return lit+lip*vec3(.09,.26,.28);
}
#ifdef FULL_SPHERE
// Procedural cloud shading only. The scientific grid uses its own texture.
float vapor(vec3 p){
 float z=floor(p.z),t=fract(p.z);
 vec2 u=p.xy+z*vec2(37.,19.);
 return mix(noise(u),noise(u+vec2(37.,19.)),t*t*(3.-2.*t));
}
float cloudDensity(vec3 q){
 vec3 p=q*vec3(5.,8.,5.);
 float a=vapor(p*.52);
 p+=vec3(1.6*a,1.65*vapor(p*.63+32.),1.4*a);
 p+=.42*vec3(vapor(p*2.),vapor(p*2.+8.),vapor(p*2.+17.));
 float f=0.,amp=.43;
 for(int j=0;j<6;j++){ f+=amp*vapor(p);amp*=.59;p=p.yzx*2.13+11.; }
 return f;
}
#endif
float elev(vec2 uv,float lod){return textureLod(earth,uv,lod).r*255.;}
// Both scales use the same depth palette and centered, metric slope.
// Keep the section's stronger local contrast confined to the open cut.
vec3 matteBed(sampler2D tex,vec2 p,vec2 span){
 vec2 stepUV=1./(vec2(textureSize(tex,0))-1.);
 vec2 dx=vec2(stepUV.x,0.),dy=vec2(0.,stepUV.y);
 float z=gridSample(tex,p);
 float w=gridSample(tex,p-dx),e=gridSample(tex,p+dx);
 float n=gridSample(tex,p-dy),s=gridSample(tex,p+dy);
 vec2 slope=vec2(e-w,s-n)/(2000.*span*stepUV);
 float light=dot(normalize(vec3(slope*14.,1.)),normalize(vec3(-.62,.61,.49)));
 vec3 shade=mix(vec3(.025,.344,.524),vec3(.005,.062,.171),smoothstep(40.,8100.,z));
 shade+=vec3(.065,.157,.112)*(1.-smoothstep(0.,550.,z));
 if(z<0.)shade=mix(vec3(.21,.33,.26),vec3(.62,.56,.38),smoothstep(0.,2300.,-z));
 return shade*(.82+.60*light);
}
// Inverse of shell() in the fixed Earth frame. Positive Z is south,
// regardless of orbit, camera tilt, longitude wrapping or display scale.
vec3 stationBed(vec3 col,vec3 w){
 vec2 km=6371.*vec2(atan(w.x,length(w.yz)),atan(w.z,w.y));
 float edge=length(km);
 if(hasRegion&&edge<96.){
   float blend=smoothstep(19.,62.,R)*(1.-smoothstep(60.,96.,edge));
   col=mix(col,matteBed(regionDepth,.5+km/192.,vec2(192.)),blend);
 }
 vec2 q=km/vec2(26.,22.4);
 float border=length(q);
 if(R>66.&&border<1.){
   vec3 detail=matteBed(survey,.5+.5*q,vec2(52.,44.8));
   float blend=smoothstep(66.,170.,R)*(1.-smoothstep(.56,1.,border));
   col=mix(col,detail,blend);
 }
 return col;
}
void main(){
#ifdef FULL_SPHERE
 // Ray/sphere intersection in camera space. The entire far sphere is visible
 // at every longitude without a clipping edge from the local cutout mesh.
 vec2 pixel=(2.*gl_FragCoord.xy/screen-1.)*extent-shift;
 vec3 ray=normalize(vec3(pixel,-CAMERA));
 vec3 center=camera(vec3(0.,CY,0.))-vec3(0.,0.,CAMERA);
 vec3 perpendicular=cross(center,ray);
 float near2=R*R-dot(perpendicular,perpendicular);
 float coverage=sat(.5+near2/max(1e-6,length(vec2(dFdx(near2),dFdy(near2)))));
 if(coverage<=0.)discard;
 vec3 vNormal=(ray*(dot(ray,center)-sqrt(max(0.,near2)))-center)/R;
 vec3 w=normalize(transpose(rot)*vNormal);
 float facing=clamp(-dot(vNormal,ray),0.,1.);
#else
 const float coverage=1.;
 if(facing<0.)discard;
 vec3 w=normalize(n);
#endif
 float morph=oceanBed?smoothstep(0.,.38,dig):smoothstep(5.,33.,R);
 if(morph>=1.){
   vec2 p=w.xz*R;
   float nearSide=smoothstep(.12,.75,-p.x*rot[2][0]);
   float frontFade=smoothstep(.42-.92*nearSide,1.12-.80*nearSide,p.y);
   float retreat=smoothstep(.005,.69,dig);
   float feather=smoothstep(-.23,1.4,p.y+.09*waveSlope.x);
   float alpha=1.-mix(feather,frontFade,retreat)*retreat;
   color=vec4(oceanClose(w,facing),alpha);
   return;
 }
 float l=-site.x;
 vec3 g=vec3(w.x,-w.y*sin(l)-w.z*cos(l),-w.z*sin(l)+w.y*cos(l));
 vec2 uv=vec2(.5+site.y/360.+atan(g.x,g.z)/(2.*PI),.5-asin(clamp(g.y,-1.,1.))/PI);
 vec2 dx=vec2(1./4096.,0.),dy=vec2(0.,1./2048.);
 // Measure pixel footprint before longitude wrapping, including the poles.
 float footprint=max(length(dFdx(g)),length(dFdy(g)))*652.;
 float lod=clamp(log2(max(1.,footprint))-.35,0.,3.);
 float h=elev(uv,lod);
 // Open water needs no bottom gradient in surface mode.
 vec2 slope=vec2(0.);
 if(oceanBed||h>159.)slope=vec2(elev(uv+dx,lod)-elev(uv-dx,lod),elev(uv+dy,lod)-elev(uv-dy,lod));
 // Lighting stays in view space as the map turns under it.
 vec3 normal=rot*w;
 vec3 light=normalize(vec3(-.66,.56,.88));
 float daylight=sat(dot(normal,light));
 float gloss=0.;
 float shade=dot(normalize(vec3(slope*.086,1.)),normalize(vec3(.7,.86,.57)));
 vec3 ocean;
 if(oceanBed){
   // Matte relief: depth tint and slope shading, with no reflected sun.
   float shelf=smoothstep(20.,150.,h);
   ocean=mix(vec3(.007,.065,.177),vec3(.013,.232,.427),shelf);
   ocean+=vec3(.01,.159,.138)*smoothstep(112.,158.,h);
   ocean+=vec3(.05,.118,.07)*smoothstep(146.,161.,h);
   ocean*=.89+.23*shade;
 }else{
   // Broad open-water reflection. Only shallow coasts tint the surface.
   vec3 eye=normalize(vec3(0.,0.,CAMERA)-camera(w*R+vec3(0.,CY,0.)));
   gloss=pow(sat(dot(normal,normalize(eye+light))),25.);
   float tropics=1.-smoothstep(.16,.92,abs(g.y));
   ocean=mix(vec3(.024,.096,.193),vec3(.012,.143,.302),tropics);
   ocean+=vec3(.006,.033,.062)*daylight;
   ocean+=vec3(.014,.163,.153)*smoothstep(156.,160.,h);
   // Break up the reflection with soft wind bands in Earth coordinates.
   vec2 band=vec2(g.x+.57*g.z,g.y+.09*g.z);
   float wind=noise(band*vec2(9.,26.))*.62+noise(band*vec2(23.,79.))*.38-.5;
   ocean+=vec3(.014,.038,.045)*wind;
   ocean+=vec3(.119,.184,.213)*gloss*(1.+.38*wind);
   ocean+=vec3(.204,.204,.175)*pow(gloss,5.+2.*wind)*(1.+.71*wind);
 }
#ifdef FULL_SPHERE
 ocean=gridOcean(uv,ocean);
#endif
 vec3 land=mix(vec3(.201,.313,.257),vec3(.564,.501,.357),smoothstep(161.,209.,h));
 land=mix(land,vec3(.817,.871,.905),smoothstep(216.,249.,h));
 land*=.77+.63*shade;
 vec3 col=mix(ocean,land,smoothstep(159.,161.,h));
 col+=oceanBed?vec3(.065,.089,.074)*gauss((h-159.)/2.3):vec3(.022,.038,.039)*gauss((h-159.)/.95);

 float sunlight=smoothstep(-.34,.91,dot(normal,normalize(vec3(-.84,.56,.45))));
 col*=mix(vec3(.14,.24,.45),vec3(1.32,1.25,1.10),sunlight);
 col+=vec3(.01,.21,.21)*smoothstep(131.,159.,h)*(1.-smoothstep(159.,161.,h))*sunlight;
 col+=vec3(.03,.29,.61)*pow(1.-sat(facing),2.4)*sunlight;
 col+=vec3(.97,.56,.24)*pow(gloss,3.)*(1.-smoothstep(159.,161.,h))*.41;

#ifdef FULL_SPHERE
 if(R<12. && !oceanBed && geoSelection.y<=0.){
   float longitude=site.y*PI/180.;
   vec3 globe=vec3(g.x*cos(longitude)+g.z*sin(longitude),g.y,g.z*cos(longitude)-g.x*sin(longitude));
   float density=cloudDensity(globe);
   float cloud=smoothstep(.49,.65,density)*(1.-smoothstep(4.,12.,R));
   float sun=sat(dot(normal,normalize(vec3(-.86,.55,.5))));
   float relief=clamp((dFdy(density)-dFdx(density))*1.55,-.13,.14);
   vec3 cloudColor=mix(vec3(.15,.25,.43),vec3(1.,.97,.89),sqrt(sun))+relief;
   col*=1.-.24*smoothstep(.44,.56,density)*(1.-smoothstep(4.,12.,R));
   col=mix(col,cloudColor,.88*cloud);
   col+=vec3(.055,.24,.49)*pow(1.-sat(facing),1.6)*(.35+.65*sun);
 }
 // Preserve the scientific grid and its legend colours.
 if(geoSelection.y<=0.)col=fillLight(col,.32);
#endif
 float limb=1.-sat(facing);
 col=mix(col,vec3(.064,.322,.59),pow(limb,3.)*(.47+.4*daylight));
 col+=vec3(.11,.37,.58)*pow(limb,10.)*(.45+.55*daylight);
 col+=vec3(.44,.69,.88)*pow(limb,49.);
 if(oceanBed&&seabed.x==1.&&R>19.)col=stationBed(col,w);
 if(morph>0.)col=mix(col,oceanClose(w,facing),morph);
 color=vec4(col,coverage);
}`
// A scalar field evaluated on a curved section. Horizontal perturbations are illustrative.
const waterVS=`
layout(location=0)in vec2 st;out vec2 uv;
void main(){
 uv=st;
 float u=(st.x*2.-1.)*2.;
 float theta=clamp(u,-1.,1.)*W;
 float side=max(0.,abs(u)-1.);
 float phi=mix(rimAngle(theta),FRONT,side);
 vec3 top=shell(theta,phi,R);
 vec3 bottom=floorPoint(vec2(clamp(u*.5+.5,0.,1.),side));
 vec3 p=mix(top,bottom,st.y);
 // Only the surface interval moves. Deeper isotherms stay anchored.
 vec3 normal=(top-vec3(0.,CY,0.))/R;
 p.y+=waveAt(normal).x*max(0.,1.-8.*st.y);
 uv.x=.5*clamp(u,-1.,1.)+.5+.25*sign(u)*side;
 uv.y=st.y*length(top-bottom)/DEPTH;
 gl_Position=project(p);
}`
const waterFS=`
in vec2 uv;out vec4 color;
vec2 levelAt(int m,int column){
 if(m<0||m>=12288)return vec2(0.);
 return texelFetch(observed,ivec2(m%4096,m/4096+3*column),0).rg;
}
vec3 heat(float t){
 vec3 w=mix(vec3(.008,.065,.17),vec3(.015,.235,.42),smoothstep(.03,.25,t));
 w=mix(w,vec3(.028,.68,.70),smoothstep(.22,.45,t));
 w=mix(w,vec3(.98,.76,.29),smoothstep(.42,.70,t));
 w=mix(w,vec3(1.,.43,.095),smoothstep(.68,.85,t));
 return mix(w,vec3(.82,.17,.086),smoothstep(.84,1.,t));
}
void main(){
 if(!gl_FrontFacing)discard;
 float x=uv.x,d=uv.y;
 float wing=clamp(-min(x,1.-x)*4.,0.,1.);
 float warp=(noise(vec2(x*9.,d*1.35)+9.)-.5)*.16+.054*sin(x*18.-d*3.)+.035*sin(x*31.+d*5.)+.017*sin(x*48.-d*7.)+.036*(fb(vec2(11.*x,2.*d))-.5);
 float z=max(0.,d+warp*smoothstep(0.,.28,d)*(1.-smoothstep(.35,.89,d)));
 float t=texture(layers,vec2(z/profileView.z,.5)).r;
 bool measured=profileView.x>.5;
 bool compare=profileView.x>1.5;
 vec2 obs=vec2(0.);
 if(measured){
   float metres=d*4800./profileView.z;
   int m=int(metres),column=compare&&x>=.5?1:0;
   obs=mix(levelAt(m,column),levelAt(m+1,column),fract(metres));
   t=obs.r;z=d;
 }
 if(profileView.x<0.){t=.18;z=d;}
 float beam=noise(vec2(x*57.-d*.95,2.))*.52+noise(vec2(x*135.-d*3.,9.))*.22+noise(vec2(x*12.-d*.26,1.))*.72;
 float wisps=fb(vec2(17.*x,4.*z));
 float bands=z+.007*wisps;
 float line=abs(fract(bands*17.+.22)-.5);
 float iso=1.-smoothstep(.004,max(.025,fwidth(bands)*25.),line);
 float glow=exp(-line*13.);
 float c=sin(bands*520.)*.021+sin(bands*219.)*.03;
 vec3 col=heat(t)*(.845+c+.055*wisps+.024*beam);

 col+=mix(vec3(.034,.18,.27),vec3(.37,.265,.135),t)*flags.y*(.5*glow+iso*.57)*exp(-z*1.45);
 col+=vec3(.009,.035,.046)*max(0.,beam-.44)*exp(-d*2.);
 col+=vec3(.02,.10,.14)*gauss((d-.52)*4.)*smoothstep(.1,.75,x);
 col+=vec3(.08,.092,.08)*wisps*exp(-d*4.);
 col=mix(col,vec3(.005,.053,.125),smoothstep(.49,1.,d)*.85);
 // The observation mask must stay distinct from even the coldest level.
 // No heat-map colour or interpolated bands across a missing interval.
 bool gap=measured&&obs.g<.99;
 if(gap)col=fillLight(mix(vec3(.012,.096,.165),deepWater,smoothstep(.3,1.,d)),.21);
 if(compare)col+=vec3(.51,.81,.86)*gauss((x-.5)*430.);
 col+=vec3(.06,.13,.15)*exp(-d*39.);
 col+=vec3(.15,.23,.25)*exp(-d*530.);
 col*=.83+.17*smoothstep(0.,.11,min(x,1.-x));
 col*=1.-.4*exp(-abs(min(x,1.-x))*92.);
 float side=smoothstep(0.,.012,wing);
 float shadow=mix(.21,.18,step(.5,x));
 col*=1.-shadow*side;
 col*=.80+.20*smoothstep(.005,.14,min(abs(x),abs(1.-x))+wing);
 col*=1.-.36*smoothstep(.32,.94,wing);
 col+=vec3(.04,.085,.12)*exp(-wing*7.)*side;

 float shaftAxis=(x-.22-.13*d)/(1.+d*.42);
 float shaft=noise(vec2(shaftAxis*38.,3.))+.52*noise(vec2(shaftAxis*96.,1.));
 col+=vec3(.002,.021,.029)*(.19+max(0.,shaft-.56))*exp(-d*2.1)*smoothstep(.08,.31,d)*flags.y;
 if(!gap)col*=1.-.24*smoothstep(.69,.91,d);
 col+=.009*(noise(gl_FragCoord.xy)-.5);
 if(modeBand.z>0.){
   float phase=2.*PI*((x-.5)*modeBand.z-playhead);
   float delta=d-modeBand.x-modeBand.y*cos(phase);
   float line=gauss(delta/max(.00028,fwidth(delta)*.94));
   col=mix(col,vec3(.86,1.,1.),line*(1.-side)*step(.99,obs.g));
 }
 if(traceAnim.z>=0.)col+=vec3(.78,.87,.52)*gauss((d-traceAnim.z)*420.);
 col=mix(col,deepWater,smoothstep(.659,1.,wing));
 color=vec4(col,1.);
}`

// Procedural ridged terrain, stored as a high-byte / low-byte height map.
const bakeBed=`
in vec2 uv;out vec4 color;
void main(){
 vec2 p=uv*vec2(2.57,1.04);
 vec2 q=p+vec2(fb(p*3.3),fb(p*3.+4.2))*.135;
 float ridge=0.,amp=.51,f=1.;
 vec2 r=vec2(q.x+q.y*.35,q.y)*5.;
 for(int i=0;i<9;i++){
   float a=sq(1.-abs(2.*noise(r)-1.));
   ridge+=amp*a*f;f=.37+.63*a;r=spin*r;amp*=.54;
 }
 float island=0.;
 for(int i=0;i<4;i++){
   vec2 pos=i==0?vec2(.35,.405):i==1?vec2(.665,.30):i==2?vec2(.86,.65):vec2(.155,.11);
   vec2 delta=(uv-pos)*vec2(2.1,1.)+(q-p-.068)*.36;
   island+=max(0.,1.-length(delta)*(i==0?3.6:4.))*(i==0?.84:.55);
 }
 float valley=gauss((uv.x-.51-.1*uv.y+ridge*.036)*18.);
 float h=.15+(.182+island*.12)*ridge+.62*island-.135*valley+.071*noise(q*8.);
 h=sat(h)*.98;
 color=vec4(floor(h*255.)/255.,fract(h*255.),ridge,1.);
}`
// The cap initially shares the planet's surface, then drops below the rim.
const lidVS=`
layout(location=0)in vec2 st;
out vec3 n;out float facing;out vec2 waveSlope;
void main(){
 float t=(st.x*2.-1.)*W;
 float a=mix(rimAngle(t),FRONT,st.y);
 n=(shell(t,a,R)-vec3(0.,CY,0.))/R;
 vec3 p=floorPoint(st);
 vec3 h=waveAt(n)*(1.-smoothstep(0.,.2,dig));
 p.y+=h.x;
 waveSlope=h.yz;
 facing=dot(rot*n,normalize(vec3(0.,0.,CAMERA)-camera(p)));
 gl_Position=project(p);
}`
const bedVS=`
layout(location=0)in vec2 st;
out vec2 uv;
void main(){uv=st;gl_Position=project(floorPoint(st));}`
const bedFS=`
in vec2 uv;out vec4 color;
void main(){
 vec3 col=texture(shadeBed,uv).rgb;
 float s=noise(vec2(uv.x*31.-uv.y*1.4,4.))+.48*noise(uv*vec2(72.,1.));
 if(seabed.x==1.){
   float depth=surveyZ(uv);
   float interval=seabed.z<150.?5.:seabed.z<600.?20.:seabed.z-seabed.y>850.?200.:100.;
   float phase=depth/interval;
   float d=abs(fract(phase+.5)-.5);
   float weight=1.-smoothstep(.0,max(.004,1.15*fwidth(phase)),d);
   float fade=smoothstep(0.,.18,1.-uv.y)*smoothstep(0.,.1,min(uv.x,1.-uv.x));
   col+=vec3(.047,.17,.18)*weight*flags.y*fade;
   if(profileView.y>=0.){
     vec2 dp=(uv-bedCursor.xy)/max(fwidth(uv),vec2(.00001));
     float axis=bedCursor.z==2.?10.:bedCursor.z==0.?dp.y:dp.x;
     col+=vec3(.25,.7,.8)*gauss(axis*.7)+vec3(1.,.74,.19)*gauss(length(dp)*.17);
   }
 }
 if(seabed.x>=2.){
   vec2 axis=uv*vec2(10.4,8.96);
   vec2 delta=abs(fract(axis+.5)-.5)/max(vec2(.00001),fwidth(axis));
   float line=1.-smoothstep(0.,1.25,min(delta.x,delta.y));
   col=vec3(.013,.075,.135)+vec3(.025,.097,.107)*line;
   col*=smoothstep(0.,.18,1.-uv.y)*smoothstep(0.,.12,min(uv.x,1.-uv.x));
 }
 col+=vec3(.005,.018,.022)*max(0.,s-.42)*exp(-uv.y*2.0)*(1.-uv.y)*smoothstep(.0,.09,min(uv.x,1.-uv.x));
 color=vec4(col,smoothstep(.015,.39,dig));
}`
const bakeLighting=`
in vec2 uv;out vec4 color;
// Use the survey's actual cell sizes for derivatives. Height stays in metres,
// the local range only affects colour contrast and grazing illumination.
vec3 regional(vec2 p){
 vec2 stepUV=1./max(vec2(textureSize(survey,0))-1.,vec2(1.));
 vec2 dx=vec2(stepUV.x,0.),dy=vec2(0.,stepUV.y);
 float a=surveyZ(p-dx-dy), b=surveyZ(p-dy), c=surveyZ(p+dx-dy);
 float d=surveyZ(p-dx), z=surveyZ(p), e=surveyZ(p+dx);
 float f=surveyZ(p-dx+dy), g=surveyZ(p+dy), h=surveyZ(p+dx+dy);
 vec2 slope=vec2(c+2.*e+h-a-2.*d-f,f+2.*g+h-a-2.*b-c)/(8.*stepUV*vec2(52000.,44800.));
 vec3 normal=normalize(vec3(slope.x*9.,1.,slope.y*9.));
 float key=sat(dot(normal,normalize(vec3(-.62,.49,.61))));
 float bounce=sat(dot(normal,normalize(vec3(.76,.32,-.5))));
 float reliefShade=sat(.5+(a+b+c+d+e+f+g+h-8.*z)/max(100.,(seabed.z-seabed.y)*.18));
 float t=sat(1.-(z-seabed.y)/max(180.,seabed.z-seabed.y));
 vec3 tint=mix(vec3(.006,.059,.142),vec3(.042,.275,.412),smoothstep(.0,.65,t));
 tint=mix(tint,vec3(.31,.66,.698),smoothstep(.60,1.,t));
 vec3 rgb=tint*(.36+.86*key+.22*bounce)*(.77+.50*reliefShade);
 // Fill the shadow side without flattening the measured slopes or contours.
 rgb=pow(rgb,vec3(1.06,.91,.87))+vec3(.002,.024,.047)*(1.-key);
 float sides=smoothstep(0.,.11,min(uv.x,1.-uv.x))*smoothstep(.0,.19,1.-uv.y);
 return mix(deepWater,fillLight(rgb,.32),sides*(.74+.26*smoothstep(.0,.12,uv.y)));
}
void main(){
 if(seabed.x==1.){color=vec4(regional(uv),1.);return;}
 vec2 dx=vec2(.00064,0.),dy=vec2(0.,.00122);
 float h=relief(uv);
 float sx=relief(uv+dx)-relief(uv-dx);
 float sy=relief(uv+dy)-relief(uv-dy);
 vec3 normal=normalize(vec3(-sx*70.,1.,-sy*95.));
 vec3 light=normalize(vec3(-.57,.72,.52));
 float lit=max(.0,dot(normal,light));
 float shadow=0.,ao=0.;
 for(int i=1;i<=6;i++){
   float s=exp2(float(i))*.0015;
   shadow=max(shadow,(relief(uv-vec2(.52,-1.)*s)-h)/s);
   ao+=clamp((relief(uv+vec2(.51,.86)*s)-h)/s,-2.,2.);
 }
 float occ=clamp(.94-.036*ao,.55,1.);
 lit*=1.-.80*smoothstep(1.8,7.,shadow);
 float h0=sat((h-.12)*1.23);
 vec3 a=mix(vec3(.025,.149,.254),vec3(.22,.51,.57),smoothstep(.06,.68,h0));
 a=mix(a,vec3(.64,.71,.68),smoothstep(.37,.81,h0));
 vec3 col=a*(.43+lit*.87)*occ+vec3(.01,.058,.092);
 col+=vec3(.005,.055,.11)*exp(-uv.y*3.);
 col=mix(vec3(.003,.04,.10),col,smoothstep(0.,.22,uv.y)*.84+.16);
 float fade=smoothstep(.0,.235,1.-uv.y)*smoothstep(.0,.148,min(uv.x,1.-uv.x));
 col=mix(deepWater,fillLight(col,.32),fade);
 color=vec4(col,1.);
}`
const rayVS=`
layout(location=0)in vec2 pt;
layout(location=1)in vec2 nextPt;
layout(location=2)in vec2 travel;
layout(location=3)in vec2 attr;
out vec2 val;out float along;out float pathKind;
vec4 curve(vec2 a){
 float theta=(a.x-.5)*2.3395/R;
 vec3 p=shell(theta,-.63/R,R-a.y*.00025);
 return project(p);
}
void main(){
 vec4 a=curve(pt),b=curve(nextPt);along=travel.x;pathKind=travel.y;
 vec2 t=normalize((b.xy/b.w-a.xy/a.w)*screen);
 float side=attr.x;
 val=vec2(side,attr.y*smoothstep(.68,.98,dig));
 gl_Position=a+vec4(vec2(-t.y,t.x)*a.w*side*21./screen,0.,0.);
}`
const rayFS=`
in vec2 val;in float along;in float pathKind;out vec4 color;
void main(){
 float d=val.x;
 float intensity=gauss(d*2.8)*.032+gauss(d*6.)*.24+gauss(d*14.)*.7;
 float pulse=gauss((along-traceAnim.x)*56.);
 vec3 tint=pathKind<.5?vec3(.035,.81,.94):pathKind<1.5?vec3(.065,.51,.91):
           pathKind<2.5?vec3(1.,.51,.09):pathKind<3.5?vec3(.71,.32,.98):vec3(.29,.88,.49);
 float head=gauss(d*3.2)*gauss((along-traceAnim.x)*164.);
 intensity*=.66+.28*smoothstep(-.02,.02,traceAnim.x-along)+.48*pulse;
 color=vec4((tint*intensity+vec3(.36)*gauss(d*22.)+vec3(.21)*head)*val.y,1.);
}`
const dotVS=`
layout(location=0)in vec3 pos;layout(location=1)in vec2 attr;
flat out float kind;
void main(){
 kind=attr.y;
 vec3 p=pos;
 if(kind==1.)p=shell(-1.16975/R,-.63/R,R-traceAnim.y*.00025);
 if(kind==5.)p=shell((receiver.x-.5)*2.3395/R,-.63/R,R-receiver.y*.00025);
 if(kind==3.||kind==6.)p=pos*R+vec3(0.,CY,0.);
 if(kind==4.)p=vec3(tip.x,-.095,-tip.y);
 gl_Position=project(p);
 if(kind==3.||kind==6.){
   gl_Position.z-=.09;
   if(dig>.0||dot(rot*pos,vec3(0.,0.,CAMERA)-camera(p))<=0.)gl_Position=vec4(3.,0.,0.,1.);
 }else if(kind==2.){
   gl_Position.z-=.09;
   if(dig>.01||dot(rot[1],vec3(0.,0.,CAMERA)-camera(pos))<=0.)gl_Position=vec4(3.,0.,0.,1.);
 }else if(dig<.66||(kind==1.&&flags.x<.5))gl_Position=vec4(3.,0.,0.,1.);
 gl_PointSize=(attr.y==2.||attr.y==3.||attr.y==6.?1.:smoothstep(.66,.99,dig))*attr.x*clamp(screen.y/900.,.65,2.);
}`
const dotFS=`
flat in float kind;out vec4 color;
void main(){
 float r=length(gl_PointCoord-.5)*2.;
 if(r>=1.)discard;
 vec3 c;
 if(kind==1.)c=vec3(.42,1.,1.)*(gauss(r*3.)*.035+gauss(r*8.)*.45+gauss(r*13.)*.8);
 else if(kind==2.)c=vec3(1.,.76,.20)*(gauss(r*2.)*.28+gauss(r*7.)*2.+gauss((r-.57)*31.)*.85);
 else if(kind==6.)c=vec3(.31,.37,.43)*gauss(r*2.);
 else if(kind==3.)c=vec3(.18,.92,.98)*(.7*gauss(r*2.)+gauss(r*6.)+gauss((r-.47)*16.)*.55);
 else if(kind==5.)c=vec3(.29,1.,.63)*(.44*gauss(r*1.8)+gauss(r*4.)*1.3+gauss((r-.44)*22.));
 else if(kind==4.)c=vec3(1.,.78,.19)*(.38*gauss(r*1.8)+gauss(r*4.)*1.3+gauss((r-.5)*22.));
 else c=vec3(.25,.74,.98)*gauss(r*1.9)*kind;
 color=vec4(c,1.);
}`

// Distances in a trajectory share a uniform east/north scale. The front
// particle and the ribbon are both projected in the scene's camera space.
const routeVS=`
layout(location=0)in vec2 coord;
layout(location=1)in vec2 tangent;
layout(location=2)in vec2 attr;
out vec2 p;
void main(){
 vec4 a=project(vec3(coord.x,-.095,-coord.y));
 vec4 b=project(vec3(coord.x+tangent.x,-.095,-coord.y-tangent.y));
 vec2 d=(b.xy/b.w-a.xy/a.w)*screen;
 vec2 t=d/max(.00001,length(d));
 p=attr;
 gl_Position=a+vec4(vec2(-t.y,t.x)*a.w*attr.x*18./screen,0.,0.);
}`
const routeFS=`
in vec2 p;out vec4 color;
void main(){
 float gap=playhead-p.y;
 float light=.22+.56*smoothstep(0.,.01,gap)+exp(-abs(gap)*34.);
 float profile=.18*gauss(p.x*2.5)+.95*gauss(p.x*8.);
 color=vec4(mix(vec3(.13,.84,1.),vec3(1.,.78,.21),smoothstep(-.006,.002,gap))*light*profile,1.);
}`
