#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uRoom;
uniform vec2 uMouse;
uniform float uGust;
uniform sampler2D uAtlas;
out vec4 fragColor;

// Three 2304 x 1152 layers with a common 1440 x 720 camera gate.
// The last 512 rows hold the soft-focus window plates and weather tiles.
const vec2 atlas = vec2(2304., 3968.);
vec4 plate(vec2 p, vec2 origin, vec2 size) {
 vec2 uv = (p - .5) * vec2(.625) + .5;
 return texture(uAtlas, (origin + clamp(uv * size, vec2(.5), size - .5)) / atlas);
}
// Duplicate edge texels make wind, steam and snow seamless when they wrap.
vec4 field(vec2 p) {
 vec3 n = texture(uAtlas, (vec2(1729.,3711.) + fract(p) * 256.) / atlas).rgb;
 return vec4(n.rg, n.b, n.g);
}
float flakes(vec2 p, vec2 origin, vec2 size) {
 return texture(uAtlas, (origin + fract(p) * size) / atlas).r;
}

float bell(float a){return exp(-a*a);}
float dist(vec2 p){return length(p*vec2(1.,.5));}
float grain(vec2 p){return fract(52.982*fract(dot(p,vec2(.06711056,.00583715))));}
float beacon(vec2 p,float t){
 float a=fract(t*.292+.035);
 float b=1.-smoothstep(.082,.24,a);
 b*=smoothstep(0.,.031,a);
 float d=dist(p-vec2(.434,.221));
 return (.012+b)*(bell(d*87.)*.75+bell(d*293.)*1.87+bell(d*505.)*2.65);
}
// The background and rooftop move by different amounts under the camera.
vec3 skyward(vec2 p,float t,float gust){

 vec2 da=uMouse;
 vec2 a=p-.004*da;
 vec2 b=p+.0025*da;
 vec4 low=field(vec2(.476,.913)*a+t*vec2(.0065,-.0007));
 vec4 high=field(a*vec2(1.27,2.32)+vec2(.011,-.0017)*t+low.bb*.039);
 float scud=smoothstep(.32,.78,low.a*.68+.34*high.a);
 float halo=dist(a-vec2(.336,.3646));
 vec3 light=vec3(1.,.515,.314);
 float peach=bell(halo*4.35);
 float veil=.65*scud+.35*low.b;
 vec3 c=(uRoom > .5
   ? plate(a,vec2(0.,3456.),vec2(768.,384.))
   : plate(a,vec2(0.),vec2(2304.,1152.))).rgb;
 float track=1.-smoothstep(.14,.62,a.y);
 c*=1.+(.43-veil)*track*.21;
 c+=light*peach*(.027+.047*low.b);
 c-=vec3(.045,.053,.068)*bell((halo-.068)/.059);
 c+=vec3(.029,-.068,-.054)*(1.-smoothstep(.0337,.0354,halo));
 c+=light*(.036-.127*smoothstep(.18,.87,high.a))*bell(halo*13.);
 c+=vec3(1.,.034,.006)*beacon(a,t);
 float tap=beacon(vec2(a.x-.25,a.y+.104),t+.69);
 c+=vec3(.83,.18,.038)*tap*.141;
 float bank=field(a*vec2(.82,2.71)+vec2(.046,-.001)*t+high.bb*.069).a;
 float farDrift=field(a*vec2(1.,6.)+vec2(.061,-.009)*t+low.ba*.057).a;
 float w=bell((a.y-.442+.087*(bank-.5))*6.34);
 vec3 air=vec3(.704,.784,.836)+vec3(.255,.073,-.041)*peach;
 float depth=bell((a.y-.534)*9.);
 c=mix(c,air,clamp(w*(.05+.56*smoothstep(.255,.91,.57*bank+.43*farDrift))+.36*depth*scud,0.,.82));
 c=mix(c,air,clamp((.49+.79*low.a)*gust,0.,.96));
 vec4 closeup=uRoom > .5
   ? plate(b,vec2(768.,3456.),vec2(768.,384.))
   : plate(b,vec2(0.,1152.),vec2(2304.,1152.));
 float heat=dist(b-vec2(.086,.448));
 float hum=.96+.06*sin(t*4.7)+.07*sin(1.65*t+.4);
 closeup.rgb+=hum*vec3(.57,.185,.017)*(bell(heat*51.)+.36*bell(heat*25.));
 c=c*(1.-closeup.a)+closeup.rgb;
 float rise=smoothstep(.545,.79,b.y);
 float closeBand=bell((b.y-.66+high.b*.047)*10.9);
 vec2 q=b*vec2(.91,6.25)+vec2(t*.129,t*.021)+vec2(.08,.10)*high.ba;
 float gusty=field(q).a;
 vec2 sand=vec2(1.51*b.x,16.67*(b.y+.126*b.x)+gusty*.084);
 float fine=field(sand+vec2(.269,.019)*t).a;
 float mist=clamp(.03+.087*gusty+.18*farDrift+.43*smoothstep(.45,.865,gusty*.71+fine*.29),0.,.87);
 float cap=bell((b.y-.699+.067*sin(b.x*4.21+1.56)+.086*(high.b-.5))*19.);
 float billow=smoothstep(.25,.84,bank*.26+gusty*.54+.2*fine);
 float visibility=clamp(.40*mist*closeBand+.24*billow*cap+.107*rise*smoothstep(.49,.92,fine),0.,.78);
 c=mix(c,air*1.125,visibility);
 float sheet=smoothstep(.18,.86,.43*gusty+.35*low.a+.22*farDrift);
 float blizzard=gust*(.42+.54*sheet+.23*closeBand);
 vec3 snow=vec3(.715,.789,.823)+.129*vec3(.64,.53,.41)*peach+.143*(low.a-.37)+.079*(bank-.51);
 c=mix(c,snow,clamp(blizzard,0.,.94));
 c+=vec3(.047,.048,.038)*rise*smoothstep(.353,.888,.47*gusty+.53*fine);
 // Depth layers use different wind speeds, eddies and focus. Snow is
 // composited before the frame and frost, so none falls on the furniture.
 vec2 wind = vec2(.144*t + .046*sin(t*1.07),-.081*t);
 // Keep shear low at flake scale, including during a whiteout.
 vec2 sway = sin(p.yx * vec2(11.,13.) + t * vec2(.81,.64)) + .26 * (low.bb-.5);
 vec2 nearUV = p + .016*uMouse + .026*sway;
 float farSnow = flakes(a*vec2(1.57,1.29)+wind*.39+sway*.009,
                        vec2(1987.,3711.),vec2(312.,254.));
 float midSnow = flakes(b*vec2(1.13,1.06)+wind+.014*sway,
                        vec2(1729.,3457.),vec2(572.,252.));
 float closeSnow = flakes(nearUV*vec2(.96,1.68)+wind*2.17,
                          vec2(1.,3841.),vec2(492.,124.));
 float spin = .79+.31*high.b+.24*low.a;
 float density = (farSnow*.37 + midSnow*.59 + closeSnow*.47)*spin;
 c=mix(c,vec3(.925,.956,1.),clamp(density*(1.+.48*gust)*(1.-.33*uRoom),0.,.88));
 return c;
}
void main(){
 vec2 uv = FlutterFragCoord().xy / uRes;
 vec2 p=uLens.xy+(uv-.5)*uLens.zw;
 float t=uTime,inside=uRoom;
 vec3 c;
 if(inside<.5)c=skyward(p,t,uGust);
 else{
  vec2 v=p+uMouse*.002;
  float hem=(1.-smoothstep(.121,.251,v.x));
  v.x+=.00215*hem*(sin(t*.413+v.y*4.76)+.32*sin(t*.878-v.y*6.57));
  vec4 room=plate(v,vec2(0.,2304.),vec2(2304.,1152.));
  vec2 w=(p-vec2(.053,.066)-uMouse*.013)/.697;
  vec3 world=vec3(0.);
  if(room.a<1.) world=skyward(w,t,uGust);
  vec3 haze=vec3(.641,.774,.85);
  world=mix(world,haze,.13);
  world*=vec3(.943,.987,1.025);
  c=world*(1.-room.a)+room.rgb;
  float dry=field(p*vec2(.63,.68)+vec2(.009,-.02)*t).a;
  float lamp=dist(v-vec2(.842,.404));
  float glow=.043*sin(2.67*t)+.041*sin(4.96*t+.6)+.014*cos(9.3*t);
  float bulb=(.954+glow);
  c+=vec3(.964,.376,.128)*(.221*bell(lamp*8.72)+.075*bell(lamp*4.9))*bulb;
  c+=vec3(.743,.184,.008)*bell(lamp*5.26)*(.06+.22*(bulb-.97));
  c.g-=.054*bell(lamp*14.);
  float dust=flakes(v*vec2(1.,1.26)+vec2(-.014,.013)*t+dry*.036,
                    vec2(497.,3841.),vec2(294.,124.));
  c+=vec3(.5,.334,.135)*dust*bell(lamp*5.82);
  float pools=bell((p.y-.697)*12.)*bell((p.x-.841)*5.9);
  c*=1.+glow*pools;
  float halo=dist(p-vec2(.288,.318));
  c+=vec3(.064,.027,.013)*bell(halo*6.2)*(.71+.73*dry)*(1.-.78*uGust);
  c+=vec3(.026,.037,.051)*bell((v.x-.324)*3.5)*(.5+.41*dry);
  vec2 steam=(v-vec2(.4518,.637))*vec2(32.,-6.5);
  if(steam.y>-.06&&steam.y<1.22&&abs(steam.x)<2.1){
   float z=steam.y;
   float n=field(vec2(.17*steam.x+.03,.23*z-.115*t)).b-.5;
   float s=field(vec2(.35*steam.x+.06,.48*z-.165*t)).a-.5;
   float x=steam.x-.41*z-.24*z*sin(4.*z-1.36*t)+n*(.61+z)+.135*s;
   float tendril=bell((x+.08)/(.10+.29*z))+.56*bell((x-.243+n*.7)/(.086+.26*z));
   float vapor=clamp(tendril*(.087+.139*s+.057*n)*smoothstep(.0,.16,z)*(1.-smoothstep(.33,1.21,z)),0.,.37);
   c+=vec3(.857,.941,.998)*vapor;
  }
 }
 vec2 edge=(uv-.5);
 float vignette=1.-(.311+.137*inside)*dot(edge,edge);
 c*=vignette;
 c=(c-.448)*vec3(1.104,1.097,1.102)+.455;
 c=max(vec3(.021,.029,.04),c);
 c+=vec3(.0024,.006,.008)*(1.-smoothstep(.0,.19,c.r));
 c+=.025*(grain(FlutterFragCoord().xy)-.5);
 fragColor=vec4(clamp(c,0.,1.),1.);
}
