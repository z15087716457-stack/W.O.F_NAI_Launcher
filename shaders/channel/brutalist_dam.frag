#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float t;
uniform vec4 view;
uniform float uBelow;
uniform vec2 uDeckOffset;
uniform float gust;
uniform sampler2D uAtlas;
out vec4 frag;

// Three overscanned views share a 1440 x 720 reference camera. On the
// crest, alpha identifies sky, water and infrastructure. Only the
// observation deck uses alpha as coverage for foreground composition.
const vec2 atlasSize = vec2(2304.,3968.);
vec4 samplePlate(vec2 p, float y) {
    vec2 px = (p - .5) * vec2(1440.,720.) + vec2(1152.,576.);
    return texture(uAtlas, (vec2(0.,y)+clamp(px,vec2(.5),vec2(2303.5,1151.5)))/atlasSize);
}
vec4 crest(vec2 p) {
    vec4 b = samplePlate(p,0.);
    return vec4(b.rgb/max(.1,b.a), b.a);
}
// The red and green channels follow the discharge trajectory. Using
// travel time instead of height lets the foam accelerate as it falls.
vec3 flowMap(vec2 p,float x) {
    vec2 px=(p-.5)*vec2(640.,320.)+vec2(512.,256.);
    return texture(uAtlas,(vec2(x,3456.)+clamp(px,vec2(.5),vec2(1023.5,511.5)))/atlasSize).rgb;
}
vec4 field(vec2 p) {
    vec3 n=texture(uAtlas,(vec2(2049.,3457.)+fract(p)*254.)/atlasSize).rgb-.5;
    return vec4(n,n.b);
}
float drift(vec2 p){return field(p).a;}
float sat(float x){return clamp(x,0.,1.);}
float bell(float a){return exp(-a*a);}
float spot(vec2 p){return length(p*vec2(1.,.5));}
float grain(vec2 p){return fract(52.982*fract(dot(p,vec2(.06711056,.00583715))));}
vec3 spills(vec2 p,vec3 c,vec3 flow,float closeView){
 float a=flow.b;
 if(a<.014)return c;
 float time=t*mix(.247,.088,closeView);
 float travel=flow.g;
 float s=flow.r;
 float phase=travel-time;
 vec2 n=vec2(s,phase);
 vec4 h=field(n*vec2(.74,1.31));
 vec4 j=field(n*vec2(2.27,3.6)+vec2(h.b*.10,h.a*.12));
 vec4 streak=field(n*vec2(4.6,1.62)+j.ba*.073);
 float w=field(n*vec2(1.02,2.1)+vec2(.13*h.a,.157*time+.23*j.b)).a;

 float curl = h.b*.29+h.a*.21+j.a*.20+streak.a*.17+w*.25;
 float band=sat(1.34-abs(.33-travel))*(.12+.27*closeView);
 a*=mix(1.,.21+.79*smoothstep(.014,.223,travel),closeView);
 c+=vec3(.94,1.,1.04)*a*(curl*(.68+band)+.055*streak.x);
 c+=vec3(.083,.111,.119)*a*smoothstep(.09,.34,.45*h.b+j.a);
 c+=vec3(.24,.28,.32)*(a*gust)*(.73+.42*h.b);
 return c;
}
// Reservoir, wind on the surface and sun glitter.
vec3 top(vec2 p){
 vec4 world=crest(p);
 vec3 c=world.rgb;
 float h=p.y-.39;
 if(world.a<.923&&h<-.025){
  vec2 cloud=vec2(.013*sin(t*.057),.0018*sin(.12*t+.28));
  cloud+=vec2(.003,.0038)*field(p*vec2(3.,1.44)-t*.0064).ba;
  cloud*=(1.-smoothstep(.219,.356,p.y))*smoothstep(.0,.06,p.y)*smoothstep(.0,.06,min(p.x,1.-p.x));
  vec4 shift=crest(p-cloud);
  c=mix(c,shift.rgb,(1.-smoothstep(.84,.937,shift.a))*(1.-smoothstep(.847,.93,world.a)));
 }
 if(world.a<.607&&h>.003){
    float w=max(.011,h);
    float tidal=smoothstep(.005,.192,h);
    vec2 q=vec2(.546*(p.x-.5),.283)/w;
    float offset=.018*t;
    vec4 r0=field(q+offset*vec2(-1.,1.12));
    vec4 r1=field(q*vec2(2.3,3.7)+r0.ba*.087+offset*vec2(1.4,-.92));
    vec4 r2=field(q*vec2(6.3,10.7)+r1.bb*.086-offset*vec2(.95,2.6));
    // Fade subpixel wavelets toward the horizon to keep highlights stable.
    float detail=smoothstep(.047,.247,h);
    vec2 n=r0.rg+.49*detail*r1.rg+.25*detail*detail*r2.rg;
    float light=.43*r0.a+.29*r1.a+.22*r2.a;
    float incidence=p.x-.084-.085*r0.a;
    float blink=(n.y+.52*n.x+.22*r1.b)*(.53+.42*detail);
    float hot=bell(incidence/(.047+.28*w));
    vec3 bright=vec3(.976,.988,1.);
    float sparkle=hot*(.25*smoothstep(.145,.374,blink)+1.29*pow(sat(blink*1.86+.071),5.));
    float shard=.49*smoothstep(.491,.746,blink);
    vec4 reflection=crest(vec2(p.x+.039*n.x,.39-h*(.93+.55*n.y)+(.055*light+.061*n.y)*tidal));
    float ref=smoothstep(.25,.76,reflection.b)*tidal;
    c+=vec3(.036,.063,.068)*(light+.63*blink);
    c=mix(c,reflection.rgb,ref*.127);
    c+=bright*(shard+sparkle+.039*n.x)*(.28+.96*tidal);
    c+=vec3(.13,.147,.123)*hot*(.82+.32*r0.a);
    c=mix(world.rgb,c,smoothstep(.012,.086,h));
 }
 c=spills(p,c,flowMap(p,0.),0.);
 float w=smoothstep(.384,.78,p.x)*smoothstep(.56,.94,p.y);
 if(w>.005){
   vec2 a=p+vec2(t*.0049,.003*t);
   float fog=drift(a*vec2(2.67,1.1))+.59*drift(a*vec2(5.1,3.1)+vec2(.0,t*.009));
   float line=.884-.226*(p.x-.38)+fog*.121;
   c=mix(c,vec3(.833,.955,1.),sat((.31+fog*.5)*w+bell((p.y-line)*14.)*(.35+gust*.43)*smoothstep(.26,.52,p.x)));
 }


 c+=vec3(.091,.065,.054)*bell(spot(p-vec2(.02,.28))*4.7);
 c*=vec3(.989,1.,1.);
 c=(c-.45)*vec3(1.094,1.07,1.108)+.45;
 return c;
}
float pin(vec2 p, vec2 o,float scale){
 float d=spot(p-o)*scale;
 return .18*bell(d*38.)+.52*bell(d*231.)+.8*bell(d*600.);
}
// The observation deck stays in front of both the mist and the flood.
vec3 under(vec2 p){
 vec3 c=samplePlate(p,1152.).rgb;
 vec3 water=flowMap(p,1024.);
 c=spills(p,c,water,1.);
 vec2 point=p+vec2(-t*.009,t*.0019);
 vec4 h=field(vec2(1.21,.692)*point);
 vec4 f=field(p*vec2(2.7,2.)+h.ba*.18+vec2(-t*.012,t*.007));
 vec4 a=field(p*vec2(.74,1.1)+f.ba*.126+vec2(-t*.013,-t*.005));
 float mid=drift(p*vec2(4.,2.)+a.bb*.14+vec2(.0,t*.010));
 float smoke=h.a+.59*f.a+.32*mid;
 float eddy=sat(.37+.72*h.a+.44*a.b+.73*f.b+.44*mid);
 vec3 light=vec3(.998,.988,.908);
 vec3 air=vec3(.497,.702,.763)+.145*smoke+.106*a.a;

 float sun=bell((p.x-.223-.26*p.y+a.b*.13)/.236)*(1.-smoothstep(.0,1.,p.y));
 float rays=field(vec2(2.16*(p.x-.231*p.y),.093*p.y)+vec2(t*.0026,.32)).a;
 c+=light*sun*(.041+.145*rays+.092*f.a);
 c+=vec3(.05,.081,.10)*smoke*(.46+.82*sun);
 float cloud=(1.-smoothstep(-.134,.28,p.y+.23*smoke))*bell((p.x-.56)/.318);
 c=mix(c,light,.43*cloud);
 float pulse=cos(t*2.21)*.46+.52;
 float beacon=pin(p,vec2(.604,.057),1.)+pin(p,vec2(.544,.184),1.27)+pin(p,vec2(.472,.346),1.75);
 c+=vec3(1.,.28,.05)*beacon*(.34+.59*pulse+.41*gust);
 vec2 q=p+vec2(t*.012,t*.019);
 float spray=sat(.5+.47*smoke+.95*drift(q*vec2(1.88,1.32)+.25*h.ba)+.21*mid);
 float splashing=bell((p.x-.427+.104*(p.y-.67)+.092*h.b)/.208)*smoothstep(.28,.81,p.y+.31*a.a+.19*mid);
 float arc=bell((p.y-.721+.14*smoke-.12*f.b+.061*sin(7.*p.x))/.139);
 float banks=smoothstep(.604,.938,p.y+smoke*.177)*(.124+.468*eddy);
 float wash=splashing*(.159+.393*spray+gust*.64)+arc*spray*(.265+gust*.39)+banks;
 c=mix(c,air+.21*sun+.17*spray,sat(wash)*.851);
 c*=vec3(.959,1.01,.998);
 c=(c-.43)*vec3(1.118,1.139,1.121)+.426;
 vec2 deck=p+uDeckOffset;
 vec4 foreground=samplePlate(deck,2304.);
 vec2 lamp=deck-vec2(.20576,.35255);
 float z=spot(lamp);
 float l=(.92+.039*sin(4.21*t)+.024*sin(t*14.1)+.043*cos(2.42*t));
 c+=vec3(.94,.46,.127)*l*bell(z*6.18)*(.076+.056*smoke);
 c=c*(1.-foreground.a)+foreground.rgb;
 float reflection=bell((deck.x-.204+.026*h.b)/.083)*smoothstep(.936,1.,p.y);
 c+=vec3(.42,.192,.03)*reflection*l*(.271+.23*f.b);
 c+=vec3(1.,.347,.074)*(bell(z*11.)*.21+bell(z*26.)*.45+.39*bell(z*61.))*l;
 c+=vec3(.7,.397,.102)*bell(lamp.y*211.)*bell(lamp.x*9.81)*.132*l;
 float rain=field(vec2(p.x+.057*p.y,p.y)*vec2(12.,.89)-vec2(.0,.35*t)).r;
 c+=vec3(.593,.77,.804)*smoothstep(.32,.51,rain)*(.056+.13*gust);
 return c;
}
void main(){
 vec2 uv = FlutterFragCoord().xy/uRes;
 vec2 p=view.xy+(uv-.5)*view.zw;
 bool low=uBelow>.5;
 vec3 c;
 if(low) c=under(p);
 else c=top(p);
 vec2 edge=(uv-.5);
 float vignette=(.231+uBelow*.381)*dot(edge,edge);
 c*=1.-vignette;
 c+=.024*(grain(FlutterFragCoord().xy)-.5);
 frag=vec4(clamp(c,0.,1.),1.);
}
