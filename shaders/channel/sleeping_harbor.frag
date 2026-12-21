#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float low;
uniform sampler2D uAtlas;
out vec4 fragColor;

// Two full-width plates, with water/depth masks and periodic noise below.
// HD doubles the pixel density without changing the normalized coordinates.
const vec2 atlas = vec2(1920.,2336.);
vec3 tex(vec2 p) {
  vec2 xy = clamp(p * vec2(1920.,960.), vec2(.5), vec2(1919.5,959.5));
  return texture(uAtlas, (xy + vec2(0.,960.*low)) / atlas).rgb;
}
vec3 aux(vec2 p) {
  vec2 xy = clamp(p * vec2(830.,415.), vec2(.5), vec2(829.5,414.5));
  return texture(uAtlas, (xy + vec2(830.*low,1920.)) / atlas).rgb;
}
float n(vec2 p) {
  return texture(uAtlas, (vec2(1663.,1921.) + 256.*fract(p/256.)) / atlas).r;
}
float bell(float x) { return exp(-x*x); }
float fb(vec2 p){
 return .52*n(p)+.277*n(p*2.03+4.76)+.145*n(p*4.27)+.058*n(p*8.87);
}
float spot(vec2 p,vec2 q,vec2 gap){vec2 s=(p-q)/gap;return exp(-dot(s,s));}
void main(){
 float t=uTime;
 vec2 p=uLens.xy+(FlutterFragCoord().xy/uRes-.5)*uLens.zw;
 vec3 m=aux(p);
 vec3 c=tex(p);
 float f=fb(p*vec2(6.,11.)+vec2(-t*.067,.086*t));
 float fog=fb(p*vec2(6.,24.)+vec2(-.135*t,t*.035)+1.9*f);
 float k=fb(p*vec2(26.,73.)+vec2(-t*.38,t*.13)+2.*fog);
  float h=mix(.717,.693,low);
  float water=smoothstep(.35,.94,m.r);
  if(water>.01){
   float d=max(.003,p.y-h);
   vec2 q=vec2((p.x-.5)*.94,.35)/(d+.057);
   vec2 a=q*vec2(9.,24.)+vec2(.71*t,-1.05*t);
   float r1=fb(a+vec2(.8*f,.4*k));
   float r2=fb(q*vec2(24.,64.)+vec2(.91*t,1.45*t)+r1*2.1);
   float r3=n(q*vec2(48.,108.)-vec2(.78*t,2.17*t)+r2);
   float wave=r1+.54*r2+.23*r3-.884;
   vec2 shift=vec2((r2-.5)*.035,wave*.48)*(d+.021);
   vec2 w=p+shift;
   float e=smoothstep(.25,.95,aux(w).r);
   vec3 watercol=mix(c,tex(w),e);
   vec3 skylight=vec3(.36,.57,.72)*(.56+.35*bell((p.x-.38)/.31));
   float s=smoothstep(.08,.53,wave);
   watercol=mix(watercol*vec3(.73,.82,.9),skylight,s*.52+.14*r2);
   watercol+=vec3(.26,.41,.49)*s*smoothstep(.38,.83,r3)*.86;
   watercol*=.71+.34*smoothstep(-.32,-.009,wave);
   c=mix(c,watercol,water);
  }
  float depth=m.g;
  float cloud=.64*fog+.36*k;
  float fogAmt=(.08+.38*depth)*smoothstep(.33,.68,cloud);
  float bank=bell((p.y-h+.10-.079*(f-.5))/.117);
  fogAmt+=bank*smoothstep(.38,.76,cloud)*(.33+.51*depth);
  float sun=spot(p,vec2(mix(.216,.59,low),.298),vec2(.29,.32));
  vec3 mist=vec3(.487,.602,.689)+sun*vec3(.305,.27,.21);
  c=mix(c,mist,min(.77,fogAmt));
  c+=vec3(.723,.828,.84)*(.056*sun+.041*bank-.024);
  c=(c-.25)*1.065+.25;
  c+=vec3(.011)*(n(FlutterFragCoord().xy)-.5);
 fragColor=vec4(clamp(c,0.,1.),1.);
}
