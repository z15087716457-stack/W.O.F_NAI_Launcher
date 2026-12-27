#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform sampler2D uAtlas;
out vec4 outColor;

// Plate 2880 x 800, shoreline 1440 x 400, periodic gradient tile 256 x 256.
// The same logical coordinates address both quality tiers.
const vec2 atlas = vec2(2880., 1200.);
vec3 plate(vec2 p) {
  vec2 texel = clamp(p * vec2(2880.,800.),vec2(.5),vec2(2879.5,799.5));
  return texture(uAtlas,texel / atlas).rgb;
}
vec3 maskAt(vec2 p) {
  vec2 texel = clamp(p * vec2(1440.,400.),vec2(.5),vec2(1439.5,399.5));
  return texture(uAtlas,(vec2(0.,800.)+texel) / atlas).rgb;
}
vec2 sampleNoise(vec2 p) {
  return texture(uAtlas,(vec2(1452.5,812.5)+256.*fract(p/256.))/atlas).rg;
}
float field(vec2 p){return sampleNoise(p).r;}
vec2 gradient(vec2 p){return sampleNoise(p)-.5;}
float fb(vec2 p){return field(p)*.62+field(p*2.32)*.253+field(p*4.86)*.127;}
float bell(float x){return exp(-x*x);}
float sat(float a){return clamp(a,0.,1.);}
float ramp(float a,float b,float x){float u=sat((x-a)/(b-a));return u*u*(3.-2.*u);}
vec3 surf(vec2 st,vec2 p,vec3 base,vec3 map,float t){
 float depth=p.y-.566;
 float z=1.2596/max(.016,depth+.027*bell(depth/.047));
 vec2 world=vec2(p.x/.94,1.)*z;
 float rock=map.b;
 float lit=ramp(.57,.95,map.g);
 float up=ramp(.003,.145,depth);
 float presence=ramp(.39,.60,map.g)*ramp(.0,.03,depth);
 float wet=ramp(.11,.38,map.r);
 float lead=dot(world,vec2(-.589,.808));
 float along=dot(world,vec2(.808,.589));
 vec2 axis=vec2(along,lead);
 vec2 local=world*vec2(1.15,3.34);
 vec2 w0=gradient(local+vec2(t*-.38,t*.57));
 vec2 w1=gradient(local*2.62+vec2(t*.31,t*1.16));
 vec2 w2=gradient(local*5.92+vec2(-t*.57,t*1.62));
 vec2 w3=gradient(local*13.62+vec2(t*.91,t*2.01));
 vec2 wave=w0+.63*w1+.36*w2+.22*w3;
 float swell=3.87*lead+1.41*t+.5*wave.y+.69*sin(.94*along-.61*t)-1.38*rock;
 float crosswave=1.54*z+.3*world.x+t*.93+.51*wave.x;
 float slope=wave.y+.35*wave.x+.23*sin(swell)+.087*sin(crosswave);
 float ruffling=wave.x*.4+.27*sin(swell)+.3*w3.y;
 // Parallax is limited to immersed surfaces. Avoid drawing a reflected copy of a rock above the surface.
 vec2 bend=vec2(.0012*wave.x,.0052*slope)*up*wet;
 vec2 uv2=st+bend;
 float clear=ramp(.5,.65,maskAt(uv2).g);
 vec3 water=mix(base,plate(uv2),clear*.65);
 float windowLight=bell((p.x+.51)/.537);
 float gloss=.11+.89*lit;
 water+=vec3(.066,.103,.132)*(.65*slope+.54*ruffling)*wet*up;
 water+=vec3(.08,.14,.15)*bell((.55-slope)*4.)*wet*up;
 float crest=ramp(.43,.74,slope+.163*w3.x);
 float glint=ramp(.54,.71,slope+.25*w3.y+.16*w2.x)*ramp(-.21,.36,wave.x+.25);
 float sheen=windowLight*(.128*crest+.59*glint)+.065*crest;
 water+=vec3(1.,.95,.85)*sheen*wet*gloss*ramp(.014,.112,depth);
 // The thin sheet of water drains more slowly than the uprush.
 float beat=.758*t+.23*along-.59+.23*sin(.832*along+.31*t);
 float lift=.67*sin(beat)+.21*sin(2.*beat-.88)+.26*cos(.39*t-.61*along);
 float tide=.299-.117*lift+.038*rock;
 vec2 f=axis*vec2(3.6,6.7)+vec2(.15*t,-lift*1.24+.20*sin(.36*t));
 float breakUp=fb(f+wave*.81);
 float lip=map.r-tide+.061*(breakUp-.48)+.008*slope;
 float film=ramp(-.027,.014,lip);
 float shore=ramp(.55,.24,map.r);
 vec3 sky=vec3(.52,.68,.83)+vec3(.35,.27,.17)*windowLight;
 float wash=shore*film;
 float exposed=ramp(.08,.27,map.r)*(1.-film);
 water=mix(water,vec3(.42,.61,.66),.24*wash);
 water=mix(water,sky,.11*exposed*(.45+.55*lit));
 water+=vec3(.078,.092,.096)*exposed*(.28+.63*lift+.4*w0.x);
 water*=1.-.105*bell((lip+.024)/.023);
 float noise=fb(f*3.8+wave*1.46+vec2(0.,.21*t));
 float froth=ramp(.381,.714,noise+.55*breakUp-.242+w3.y*.134);
 float rim=bell((lip-.013)/.024);
 float trail=film*ramp(.19,.02,lip);
 float washFoam=rim*(.255+.57*froth)+trail*(.045+.4*froth)*(.77+.22*sin(beat));
 float skirt=ramp(.36,.99,rock)*wet;
 float burst=.55+.33*sin(swell-.36)+.14*sin(t*1.08+along*.91);
 float fringe=skirt*(.07+froth*.74)*burst;
 float crestFoam=ramp(.76,.998,cos(swell))*(.3+.61*noise)*ramp(.41,.69,breakUp);
 float ridge=.289*wet*crestFoam*up*(.84*rock+.5);
 float foam=(washFoam+fringe+ridge)*ramp(.03,.145,map.r);
 float reveal=presence*ramp(.012,.075,map.r);
 vec3 c=mix(water,vec3(.937,.984,1.)*(.72+.35*lit),sat(foam));
 return mix(base,c,reveal);
}
void main(){
 vec2 st=uLens.xy+(FlutterFragCoord().xy/uRes-.5)*uLens.zw;
 vec2 p=vec2((st.x-.5)*3.6,st.y);
 vec3 c=plate(st);
 vec3 map=maskAt(st);
 float t=uTime;
 float clouds=fb(vec2(p.x*2.47-.076*t,p.y*3.45+.011*t)+vec2(56.2,94.3));
 if(p.y>.566&&map.g>.35)c=surf(st,p,c,map,t);
 if(p.y<.566){
   float vapour=map.g*map.b*ramp(.566,.458,p.y);
   c+=vec3(.094,.074,.056)*(clouds-.5)*vapour;
 }
 float sun=bell((p.x+.59)/.38)*bell((p.y-.19)/.331);
 c+=vec3(.98,.79,.54)*sun*(.032+.021*sin(t*.335));
 float ground=ramp(.36,.61,p.y);
 c*=1.-.086*ramp(.259,.775,clouds)*ground;
 outColor=vec4(clamp(c,0.,1.),1.);
}
