#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uHall;
uniform vec2 uMouse;
uniform sampler2D uAtlas;
out vec4 fragColor;

// Two 2:1 plates, two masks (meadow, sunlight, mirror or sky),
// cloud panorama and wrapped noise. HD doubles the atlas density.
const vec2 atlas = vec2(1920.,2440.);
vec3 color(vec2 uv) {
  vec2 xy=clamp(uv*vec2(1920.,960.),vec2(.5),vec2(1919.5,959.5));
  return texture(uAtlas,(xy+vec2(0.,960.*uHall))/atlas).rgb;
}
vec3 mapAt(vec2 uv) {
  vec2 xy=clamp(uv*vec2(768.,384.),vec2(.5),vec2(767.5,383.5));
  return texture(uAtlas,(xy+vec2(768.*uHall,1920.))/atlas).rgb;
}
float n(vec2 p) {
  return texture(uAtlas,(vec2(1537.,2182.)+256.*fract(p/256.))/atlas).r;
}
vec3 clouds(vec2 uv) {
  vec2 xy=clamp(uv*vec2(384.,260.),vec2(.5),vec2(383.5,259.5));
  return texture(uAtlas,(xy+vec2(1536.,1920.))/atlas).rgb;
}
float bell(float x) {return exp(-x*x);}
float fb(vec2 p){return n(p)*.56+n(p*2.03)*.278+n(p*4.09)*.162;}
float beam(vec2 p,float center,float width){return bell((p.y-.765*p.x-center)/width);}
void main(){
 vec2 p=uLens.xy+(FlutterFragCoord().xy/uRes-.5)*uLens.zw;
 vec2 aim=uMouse*vec2(.009,.007);
 vec3 m=mapAt(p);
 float t=uTime;

 float coverCycle=.5+.5*cos(t*.347-.18+1.66*p.x-.7*p.y);
 float sky=fb(p*vec2(2.1,1.1)+vec2(-t*.043,.015*t));
 float shade=.38*smoothstep(.38,.74,sky)+.62*coverCycle;
 float curtain=(1.-uHall)*bell((p.x-.313-.045*sin(t*.91))/ .069)*bell((p.y-.48)/.32);
 vec2 q=p;
 // Continuous low-amplitude sway. A broad front crosses the room
 // with a second, gentler component at a different angle and period.
 float movement=0.;
 if(m.r>.012){
  float depth=smoothstep(.35,.96,p.y);
  float sway=.72*sin(7.8*p.x+2.3*p.y-.88*t)+.28*sin(11.1*p.y-4.7*p.x-.53*t);
  movement=sway*m.r*mix(.14,1.,depth);
  vec2 source=p-vec2(.00148,.00021)*movement;
  q=mix(p,source,smoothstep(.28,.68,mapAt(source).r));
 }
 vec3 c=color(q);
 float sun=m.g;
 float cover=.294*(1.-shade);
 // The plaster is already close to white. Attenuate its diffuse bounce
 // with the daylight, while the sunlit grass has a larger exposure range.
 float sunlight=mix(.075,.84,m.r);
 c*=1.-cover*(.459+sunlight*sun);
 c*=1.-cover*beam(p,.064,.314)*.185;
 c*=1.-.047*curtain;
 float glimmer=.007*movement;
 c+=c*glimmer*(.73+.88*sun);
 float streak=beam(p,.027,.106)+.42*beam(p,-.129,.049)+.73*beam(p,.211,.089);
 float shafts=streak*bell((p.x-.176)/.319);
 float wash=uHall<.5?bell((p.x-.048)/.304)*bell((p.y-.468)/.39):bell((p.x-.29)/.31)*bell((p.y-.193)/.6);
 c+=vec3(1.,.88,.543)*(.031*shafts+.048*wash)*(.488+.74*shade);
 if(m.b>.01){
  float inside=smoothstep(.29,.81,m.b);
  if(uHall<.5){
   vec2 local=(p-vec2(.391,.384))*vec2(2.,1.);
   vec2 reflected=p+vec2(.34,.68)*aim;
   vec3 night=mix(color(p),color(reflected),smoothstep(.6,1.,mapAt(reflected).b));
   float line=bell((local.x+local.y*.159+.083-.012*sin(t*.651))/.013);
   float scatter=bell((local.x+local.y*.16+.09)/.048);
   night+=vec3(.59,.78,1.)*(.068*line+.038*scatter);
   night+=vec3(.04,.105,.13)*.51*bell(length((p-vec2(.405,.298))*vec2(2.,1.))/.08)*(.8+.2*cos(.97*t));
   c=mix(c,night,inside);
  }else{
   vec2 skyUV=vec2(.153+p.x*1.28+.047*sin(.118*t),.14+1.03*p.y+.005*sin(t*.139));
   vec3 cloud=clouds(skyUV);
   cloud=mix(cloud,vec3(.983,.967,.92),.081+.45*smoothstep(.36,.927,p.y));
   c=mix(c,cloud,inside*.908);
  }
 }
 float tint=(1.-uHall)*bell((p.x-.54)/.72)*bell((p.y-.495)/.76);
 c=mix(c,c*vec3(1.006,1.008,.991)+vec3(.002,.002,.003),tint);
 c*=1.-.072*bell((p.x-.912)/.24)*bell((p.y-.408)/.51);
 c=1.-max(vec3(.0),1.-min(c,vec3(.856))-.154*(1.-exp(-max(vec3(0.),c-.856)*7.52)));
 float grain=n(FlutterFragCoord().xy);
 c+=vec3((grain-.5)*.019);
 fragColor=vec4(clamp(c,0.,1.),1.);
}
