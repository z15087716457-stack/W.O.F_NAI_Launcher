#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float time;
uniform vec4 uLens;
uniform float low;
uniform float call;
uniform vec3 uBoat;
uniform vec3 uFarBoat;
uniform float uStroke;
uniform sampler2D uAtlas;
out vec4 outColor;

// Top to bottom: two 1800x900 plates, their water/depth/fall maps,
// then 48 rowing poses, a common bow, sails and a wrapped noise tile.
const vec2 atlas = vec2(1800.,3960.);
vec4 plate(vec2 p, float band) {
  vec2 px = clamp(p*vec2(1800.,900.),vec2(.5),vec2(1799.5,899.5));
  return texture(uAtlas,(px+vec2(0.,900.*band))/atlas);
}
vec3 scene(vec2 p) {return plate(p,low).rgb;}
vec4 maskAt(vec2 p) {
  vec4 m = plate(p,low+2.);
  // Alpha carries pier & lamppost occlusion independently of WebP chroma.
  return vec4(m.rgb/max(.3,m.a),m.a);
}
float n(vec2 p) {
  return texture(uAtlas,(vec2(1441.,3601.)+fract(p/256.)*256.)/atlas).r;
}
vec2 n2(vec2 p) {
  return vec2(n(p+vec2(41.,86.)),n(p+vec2(123.,37.)))-.5;
}
float gauss(float d){return exp(-d*d);}
float sat(float a){return clamp(a,0.,1.);}
float fractal(vec2 p){return n(p)*.52+n(p*2.21)*.28+n(p*5.84)*.14+n(p*12.)*.06;}
float mist(vec2 p,vec2 center,vec2 scale){
 vec2 d=(p-center)/scale;
 return exp(-dot(d,d));
}
vec3 wave(vec2 p,vec3 base,vec3 info){
 float x=p.x,y=p.y;
 float t=time;
 float dy=max(.014,y-mix(.267,.613,low));
 float dis=mix(.425,.131,low)/(dy+mix(.086,.033,low));
 dis=5.2-5.2*exp(-dis/5.2);
 vec2 v=vec2((x-.5)*dis,dis)*mix(1.,.76,low);
 vec2 a=n2(v*vec2(36.,49.)+vec2(.63,-1.)*t);
 vec2 b=n2(v*vec2(76.,138.)+a*.76+t*vec2(-1.06,1.75));
 vec2 c=n2(v*vec2(173.,363.)+b*1.03+vec2(t*1.42,t*2.6));
 vec2 d=n2(v*vec2(314.,600.)+c+t*vec2(-1.6,4.));
 vec2 shift=(a*.52+b*.65+c*.47+d*.32);
 float large=mix(.0066+.012*dy,.006+dy*.118,low);
 vec2 q=p+shift*vec2(.52,1.42)*large;
 vec3 col=scene(q);
 float ok=smoothstep(.32,.95,maskAt(q).r);
 col=mix(base,col,ok*.95);
 float w=(shift.x*.94+shift.y*.79);
 col*=.998+.175*w;
 col+=vec3(.05,.108,.121)*w;
 float streak=sin(28.*v.x+131.*v.y+3.76*t+b.x*3.4+a.y*5.);
 col+=vec3(.039,.05,.051)*streak*(.4+.3*low);
 float sun=gauss((x-mix(.247,.586,low)+w*.062)/(.037+.19*dy));
 float shine=smoothstep(.52,.92,shift.x+shift.y*.59+c.y*.46+.12*streak);
 shine+=smoothstep(.78,1.,w+.24*streak)*.33;
 float crest=smoothstep(.81,.99,w+.095*streak);
 float sparkle=(.23+sun*1.85)*shine+.56*crest;
 col+=vec3(1.,.942,.784)*(sparkle+.142*sun+.032)*mix(.28,1.,info.g);
 if(low>.5){
  vec2 k=vec2(x*51.,y*121.);
  vec2 u=n2(k*.37+vec2(.27*t,.46*t));
  float caustic=abs(n(k+u*1.81+vec2(t*.3,-t*.5))-.51);
  col+=vec3(.062,.207,.195)*gauss(caustic/.051)*smoothstep(.69,1.,y)*(.16+.43*n(k*.2));
  col+=vec3(.0,.059,.037)*gauss((x-.57)/.18);
 }else{
  float r=1.-smoothstep(.279,.328,y);
  col=mix(col,base,r*.85);
  col+=r*vec3(.097,.13,.157)*(.32+fractal(p*vec2(79.,1080.)+vec2(-.11*t,t*.53))-.5);
  col+=r*vec3(.75,.7,.65)*gauss((p.x-.219)/.061)*smoothstep(.71,.93,n(p*vec2(86.,1376.)+vec2(-.31*t,.59*t)));
  col+=vec3(.34,.25,.158)*r*(.078+sun*1.4*shine);
 }
 return col;
}
vec3 torrents(vec2 p,vec3 base){
 float nearF=smoothstep(.65,.78,p.y);
 float z=p.y-.802-.163*(p.x-.454)*(p.x-.454);
 float a=nearF*sat(z*4.83);
 vec2 s=vec2(p.x*435.,p.y*36.);
 s.x-=nearF*4.*(p.x-.47)*z*15.;
 float t=time;
 float y=mix(p.y*129.,sqrt(max(0.,z+.037))*25.,nearF);
 float u=y-t*mix(5.9,4.68,nearF);
 float band=fractal(vec2(s.x*.37,u*.37));
 vec2 q=vec2(s.x+1.7*band,u*1.37);
 float v=n(q);
 float vapor=fractal(vec2(s.x*.12-t*.6,u*.74));
 float foam=.47*v+.24*n(q*2.44+v*2.)+.29*n(vec2(s.x*2.07,u*.48));
 float stripe=n(vec2(s.x*.36+foam*.92,17.+p.y*.31-time*.103));
 float f=(stripe*.3+.34*band+.36*foam);
 vec3 stream=mix(vec3(.076,.257,.342),vec3(.991,1.,.996),smoothstep(.16,.798,f+.23*(vapor-.49)+.085*a));
 stream+=vec3(.063,.086,.097)*(foam-.45);
 stream=mix(stream,vec3(.85,.94,.98),.43*a*sat(vapor*1.75));
 return mix(base,stream,.68+.28*nearF);
}
// Local coordinates on the water, mirrored for the distant gondola.
vec3 ferry(vec3 col, vec2 p, vec3 boat, float visible) {
  vec2 q = (p * vec2(1800.,900.) - boat.xy) / vec2(boat.z,abs(boat.z));
  if (q.x < -200. || q.x > 126. || q.y < -59. || q.y > 57.) return col;
  float phase = time*2.5;
  q.y -= .009*sin(phase)*q.x;
  vec3 c = col;
  if (q.y > -31.) {
    vec2 drift = n2(q*vec2(.08,.41)+vec2(time*1.2,-time*.83));
    float f = sat((54.-q.x)/225.);
    float trail = abs(q.y+drift.y*4.)-4.-f*f*27.;
    c += vec3(.37,.65,.72)*gauss(trail/3.)*(1.-f)*sat(f*12.)*(.56+drift.x);
    float shadow = gauss((q.x+drift.x*36.)/80.)*gauss((q.y-10.+drift.y*7.)/8.);
    c = mix(c,vec3(.024,.104,.15),shadow*.95);
    float refl = gauss((q.x+drift.x*33.)/38.)*gauss((q.y-24.)/10.);
    c = mix(c,vec3(.53,.28,.18),.48*refl*(.5+drift.y));
  }
  if(q.y < 16. && q.x > -138.) {
    vec2 tile = vec2(mod(uStroke,12.),floor(uStroke/12.))*vec2(120.,90.);
    vec2 px = q*1.1 + vec2(156.,66.);
    if (px.x<119.) {
      px.x = clamp(px.x,.5,119.5);
      px += tile;
    } else {
      px += vec2(1440.-83.,270.);
    }
    vec4 hull = texture(uAtlas,(vec2(0.,3600.)+px)/atlas);
    c = c*(1.-hull.a)+hull.rgb;
  }
  return mix(col,c,visible);
}

void main(){
 vec2 uv=FlutterFragCoord().xy/uRes;
 vec2 p=uLens.xy+(uv-.5)*uLens.zw;
 vec4 maskInfo=maskAt(p);
 vec3 data=maskInfo.rgb;
 vec3 col=scene(p);
 float t=time;
 float water=smoothstep(.33,.89,data.r);
 float fall=smoothstep(.29,.77,data.b);
 float sky=(1.-smoothstep(.013,.062,data.g))*(1.-water)*(1.-fall);
 float horizon=mix(.267,.613,low);
 sky*=1.-smoothstep(horizon-.027,horizon,p.y);
 if(sky>0.){
   float drift=.0128*sin(t*.072)+.0038*sin(t*.149+.37);
   vec2 q=p-vec2(drift,.00058*sin(t*.127));
   vec3 m=maskAt(q).rgb;
   col=mix(col,scene(q),sky*(1.-smoothstep(.01,.061,m.g)));
 }
 if(water>.001)col=mix(col,wave(p,col,data),water);
 if(fall>.01)col=mix(col,torrents(p,col),fall);
 float depth=(1.-water)*data.g;
 if(low<.5){
  float left=1.-smoothstep(.283,.441,p.x);
  float back=mist(p,vec2(.421,.373),vec2(.16,.038));
  float y=.506-.244*max(0.,p.x-.24);
  float bank=gauss((p.y-y)/.030)*left+gauss((p.y-.501-(p.x-.807)*.34)/.032)*smoothstep(.672,.848,p.x);
  float high=mist(p,vec2(.944,.368),vec2(.121,.04));
  float arc=.80+.65*(p.x-.459)*(p.x-.459);
  float front=gauss((p.y-1.043)/.117)*gauss((p.x-.561)/.26);
  float hot=max(bank+.6*back,high*1.04)*(1.-smoothstep(.226,.36,depth));
  if(hot+front>.0001 || (p.y>.69 && p.x>.26 && p.x<.81)){
  float s=fractal(p*vec2(51.,26.)+vec2(-t*.53,t*.38)+.63*n2(p*12.-t*.17));
  float a=fractal(p*vec2(163.,92.)+1.4*s+vec2(-t*1.04,t*1.03));
  float fog=hot*(.34+.66*s+.315*a)+front*(.24+.59*s+.25*a);
  fog+=mist(p,vec2(.477,.933),vec2(.11,.11))*smoothstep(.56,.78,s)*.38;
  col=mix(col,vec3(.781,.931,.988),sat(fog)*.85);
  float crest=gauss((p.y-arc)/.009)*smoothstep(.352,.365,p.x)*(1.-smoothstep(.74,.755,p.x));
  col+=vec3(.22,.24,.25)*(crest*(s+.24*a));
  }
  float glint=gauss((p.y-.53)/.47)*gauss((p.x-.32)/.166);
  col+=vec3(.067,.049,.024)*glint;
  float trail=gauss((p.y-.286)/.044);
  col+=vec3(.16,.119,.095)*trail*gauss((p.x-.183)/.229);
  float r=length((p-vec2(.682,.476))*vec2(2.,1.));
  col+=vec3(.98,.57,.17)*call*(.68*gauss(r/.064)+.9*gauss((r-.043)/.006));
  col+=vec3(.19,.16,.125)*gauss((p.x-.632)/.04)*gauss((p.y-.178)/.07);
 }else{
  if(depth>.18&&p.y>.32&&p.y<.853){
    float glint=n(p*vec2(34.,85.)+vec2(-t*.411,t*.54));
    col+=vec3(.09,.16,.164)*smoothstep(.56,.95,glint)*gauss((p.y-.645)/.112);
  }
  float r=length((p-vec2(.26059,.53993))*vec2(2.,1.));
  col+=vec3(.94,.53,.17)*call*(gauss(r/.071)*.49+gauss(r/.031)*.94);
 }
 float sunrim=mist(p,vec2(.082,.201),vec2(.225,.236));
 float shadow=fractal(p*vec2(4.2,3.7)+vec2(-t*.034,t*.014));
 col*=1.-.21*smoothstep(.49,.756,shadow)*(1.-sky);
 col*=1.-.179*dot((p-.5)*vec2(1.53,1.39),(p-.5)*vec2(1.53,1.39));
 col+=vec3(1.,.826,.65)*sunrim*.119;
 col=col*vec3(1.024,1.021,1.01);
 col+=vec3(.014,.016,.022);
 col=mix(col,vec3(dot(col,vec3(.24,.62,.14))),.031);
 col=mix(col,col*vec3(.91,.95,1.015)+vec3(.001),sky*.71);
 col=min(col,vec3(.83))+.175*(1.-exp(-max(vec3(.0),col-.83)*6.4));

 col+=vec3(.013)*(n(FlutterFragCoord().xy)-.5);
 if(low>.5 && p.y>.57) {
   float visible=smoothstep(.37,.98,maskInfo.a);
   col=ferry(col,p,uFarBoat,visible);
   col=ferry(col,p,uBoat,visible);
 }
 outColor=vec4(clamp(col,0.,1.),1.);
}
