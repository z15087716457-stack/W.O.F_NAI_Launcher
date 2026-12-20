#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform vec2 uStage;
uniform sampler2D uAtlas;
out vec4 fragColor;

// The projected mantle with its gills dark occupies the top 2048 x 768.
// Beneath it are the isolated emission, vessel, blurred sky and swell noise.
const vec2 atlas = vec2(2048.,1280.);
const float horizon = 675.; // Waterline in the projected atlas.
const float focal = 1280.;
const float cameraHeight = 3.0;
const float boatDistance = 93.;
float sat(float v) { return clamp(v,0.,1.); }
float bell(float x) { return exp(-x*x); }
float noiseAt(vec2 p) {
  vec2 texel = vec2(1536.5,768.5)+mod(p,511.);
  return texture(uAtlas,texel/atlas).r;
}
vec3 plate(vec2 p) {
  return texture(uAtlas,clamp(p*1.024,vec2(.5),vec2(2047.5,767.5))/atlas).rgb;
}

vec3 air(vec2 p) {
  float t = uTime;
  float anchor = 1.-smoothstep(545.,680.,p.y);
  float mass = smoothstep(440.,689.,p.x);
  float pulse = sin(.575*t-.0052*p.x+1.43);
  float breath = .5*(1.+pulse)*(.68+.32*cos(.222*t-.003*p.x));
  // Keep the waterline fixed as the mantle rises. Thin tendrils lag behind.
  vec2 drift = vec2(-9.4*sin(.073*t)+4.8*(cos(.16*t)-1.),
                    7.8*(sin(.231*t-.73)+.667)+3.1*(cos(.121*t)-1.));
  drift.y += 4.1*(sin(p.x*.0068-t*.308)-sin(p.x*.0068))
             +2.76*(sin(.313*t-p.x*.0037)+sin(p.x*.0037));
  drift.y += (p.y-340.)*(.008*pulse)*smoothstep(80.,320.,p.y);
  vec2 q = p+(uMouse*vec2(12.,7.)-drift)*anchor*(.16+.84*mass);
  float tail = smoothstep(399.,596.,p.y+.082*(p.x-925.))*mass;
  q.x += tail*(7.4*sin(.016*p.x+.013*p.y-.46*t)+
               3.6*sin(.061*p.x+.026*p.y-.66*t)-5.*uMouse.x);
  // The tiny flock wheels through the bright opening behind the ship.
  float flock = bell((p.x-404.)*.0065)*bell((p.y-493.)*.013);
  q += flock*vec2(28.*sin(.161*t),-9.*sin(.292*t+.032*p.x));
  vec3 col = plate(q);
  if (q.x>719. && q.x<1718. && q.y<499.) {
    vec2 uv = clamp(q*1.024-vec2(736.,0.),vec2(.5),vec2(1023.5,511.5));
    vec3 emission = texture(uAtlas,(uv+vec2(0.,768.))/atlas).rgb;
    col += emission*vec3(1.14,.94,.85)*(.34+1.03*breath*sqrt(max(0.,breath)));
  }

  if (p.y>388.) {
    vec2 st = p*vec2(.0056,.018)+t*vec2(-.074,.016);
    float gust = noiseAt(st);
    float f = .47*gust+.34*noiseAt(2.27*st+gust)+.19*noiseAt(4.66*st+15.);
    float streak = bell((p.y-576.+46.*(f-.5)+11.*sin(p.x*.024-.31*t))*.022);
    float spray = bell((p.y-655.+78.*(f-.57))*.037);
    col += vec3(.76,.9,1.)*(.18*streak*(f-.39)+.16*spray*(f-.37))
        *smoothstep(436.,627.,p.y)*mass;
  }
  return col;
}

// Dispersion in metres. Project the large swells before adding capillaries
// so a distant patch of ocean moves much less than one beneath the camera.
vec3 ocean(vec2 p, vec2 ship) {
  float t = uTime*.72;
  float dy = p.y-horizon;
  // Compress the far field as waves become smaller than one pixel.
  float z = cameraHeight*focal/(dy+44.*exp(-dy*.009));
  vec2 dir = vec2((p.x-1000.)/focal,1.);
  vec2 pan = vec2(uMouse.x*1.52+sin(.087*uTime)*.42,0.);
  vec2 sea = dir*z+pan;
  vec4 kx = vec4(.102,-.276,.31,.86);
  vec4 kz = vec4(.247,.163,.442,.285);
  vec4 omega = vec4(1.619,1.772,2.301,2.981);
  vec4 offset = vec4(0.,1.9,4.81,2.1)-omega*t;
  vec4 amp = vec4(.392,.262,.188,.083);
  float fade = smoothstep(4.,82.,dy);
  vec4 phase = kx*sea.x+kz*sea.y+offset;
  float height = dot(amp,sin(phase));
  sea -= dir*1.96*height*fade;
  phase = kx*sea.x+kz*sea.y+offset;
  vec4 h = sin(phase)*amp;
  vec4 c = cos(phase)*amp;
  vec2 slope = vec2(dot(kx,c),dot(kz,c));
  vec3 crossPhase = vec3(-.54,.52,2.45)*sea.x+vec3(1.12,1.68,1.09)*sea.y
                  +vec3(2.4,.2,1.62)-t*vec3(3.493,4.154,5.129);
  vec3 height2 = vec3(.070,.047,.024)*fade;
  vec3 c2 = cos(crossPhase)*height2;
  slope += vec2(dot(c2,vec3(-.54,.52,2.45)),dot(c2,vec3(1.12,1.68,1.09)));
  vec2 flow = vec2(.43,.202)*uTime;
  sea.y -= dot(height2,sin(crossPhase))*2.25;
  vec2 a = sea*vec2(1.42,2.34)-flow*1.46;
  vec2 b = sea*vec2(3.08,7.25)+flow*2.24;
  vec2 d = sea*vec2(8.86,13.52)+flow*vec2(2.96,-4.6);
  vec2 micro = vec2(noiseAt(a),noiseAt(a+89.))-.5;
  vec2 chop = vec2(noiseAt(b),noiseAt(b-21.))-.5;
  vec2 fine = vec2(noiseAt(d),noiseAt(d+57.))-.5;
  chop *= smoothstep(21.,139.,dy);
  fine *= smoothstep(54.,213.,dy);
  vec2 norm = .44*slope+.227*micro+.162*chop+.096*fine;
  norm *= mix(.36,1.,fade);
  norm += vec2(1.,-1.)*(height*.018);
  float crest = dot(h,vec4(.267,.321,.54,.906));
  crest += dot(sin(crossPhase)*height2,vec3(1.243,1.759,2.682));
  float vertical = dy/focal;
  float angle = sat(vertical+dir.x*norm.x-norm.y);
  float fresnel = pow(1.-angle,5.);
  vec2 r = vec2(p.x,horizon-dy);
  r += vec2(norm.x*460.-dir.x*norm.y*234.,norm.y*1709.)*(.554+1.24*vertical);
  vec2 uv = clamp(r*.256,vec2(.5),vec2(511.5,171.));
  vec3 sky = texture(uAtlas,(uv+vec2(1024.,1056.))/atlas).rgb;
  float light = bell((p.x-381.)*.0025);
  float brightness = sat(.5+height*.64+.9*crest);
  vec3 deep = vec3(.022,.065,.084)*mix(.51,1.68,brightness);
  float reflectance = sat(.62+1.87*norm.y-.82*norm.x+.18*chop.y);
  vec3 col = mix(deep,sky,mix(.095,.62,fresnel)*reflectance);
  col += .037*sky;
  vec2 sun = (r-vec2(433.,457.))*vec2(.0036,.0061);
  float spec = exp(-dot(sun,sun))*pow(sat(.77-3.2*norm.x+.34*fine.y),5.);
  col += vec3(1.,.931,.765)*spec*(.065+.13*light);
  float foam = smoothstep(.31,.51,crest+.26*micro.x+.28*chop.y+.154*fine.x)*fade;
  col += mix(vec3(.184,.285,.31),vec3(.36,.44,.46),light)*foam*sat(.32+1.8*fine.y+chop.x);
  // The keel and broken streaks of warm light follow the boat, even at rest.
  vec2 rel = p-ship;
  float depth = max(0.,rel.y);
  float smear = rel.x+(36.+depth*.47)*(norm.x+.48*micro.x);
  float keel = bell(smear*.0143)*bell(rel.y*.033);
  float wake = bell((rel.y-.020*abs(rel.x)+micro.x*5.)*.26)*bell((rel.x+13.)*.0077);
  col *= max(.02,1.-.85*keel-.49*wake);
  float streak = bell((smear-20.)/(19.+depth*.14))+.42*bell((smear+28.)/(12.+depth*.11));
  float flicker = sat(.31+norm.y*2.04+chop.y*1.73+.69*fine.y+.95*micro.x*(1.-fade));
  float amber = (.14+1.18*flicker*flicker*flicker)*streak*exp(-depth*.0132)*smoothstep(0.,9.,rel.y);
  col += vec3(1.,.416,.094)*amber;
  col += vec3(.69,.74,.736)*wake*(.03+.27*flicker)*smoothstep(28.,97.,abs(rel.x));
  vec2 lens = (p-vec2(1000.,500.))*vec2(.000735,.00163);
  col *= vec3(.87,.974,1.018)*(1.047-.303*dot(lens,lens));
  float fog = exp(-max(0.,dy-3.-micro.x*7.)*.039);
  return mix(col,plate(vec2(p.x,horizon)),fog);
}

vec3 vessel(vec3 col,vec2 v) {
  v.y -= (.019*sin(1.53*uTime)+.009*cos(2.17*uTime-.71))*v.x;
  vec2 q = v/.382+vec2(210.,241.);
  vec2 texel = clamp(q*.4,vec2(1.5),vec2(166.5,108.5));
  vec2 uv = texel+vec2(1024.,768.);
  vec2 r = vec2(.54,.54);
  vec4 ship = .25*(texture(uAtlas,(uv+r)/atlas)+texture(uAtlas,(uv-r)/atlas)
          +texture(uAtlas,(uv+vec2(r.x,-r.y))/atlas)+texture(uAtlas,(uv+vec2(-r.x,r.y))/atlas));
  float line = 237.3+2.2*sin(v.x*.12+uTime*2.12)+1.4*sin(v.x*.24+uTime*1.9);
  ship *= (1.-smoothstep(line-3.,line+4.,q.y))*smoothstep(0.,8.,q.y);
  ship *= 1.-smoothstep(202.,210.,abs(q.x-210.));
  col = col*(1.-ship.a)+ship.rgb*.92+vec3(.017,.023,.029)*ship.a;
  float cabin = bell(length((q-vec2(241.,139.))*vec2(.014,.026)));
  float lamp = bell(length(q-vec2(304.,133.))*.030);
  float beacon = bell(length(q-vec2(235.,28.))*.037)*bell((fract(uTime*.39)-.15)*7.);
  return col+vec3(1.,.432,.098)*(.219*cabin+.18*lamp)+vec3(1.,.158,.053)*beacon*.55;
}

void main() {
  vec2 uv = FlutterFragCoord().xy/uRes;
  float ratio = uRes.x/uRes.y;
  float framing = smoothstep(0.,.36,1.-uStage.y);
  float span = min(2000.,mix(800.,1000.,framing)*ratio);
  float left = .30*(2000.-span)+max(0.,1350.-span)*.115;
  // Keep one continuous horizon under both translucent sidebars. Position
  // the boat within the clear aperture so it remains a visible scale cue.
  float openWidth = span*uStage.y;
  float focus = 600.-span*(uStage.x+.31*uStage.y);
  left = mix(left,clamp(focus,0.,2000.-span),framing);
  // Keep the back above the frame even on a tall canvas. The far plate
  // and the perspective water share a waterline, but the ship and waves
  // must keep square pixels as the aperture changes.
  float viewHeight = span/ratio;
  float skyHeight = min(viewHeight,mix(669.,710.,smoothstep(1.55,2.8,ratio*uStage.y)));
  float row = uv.y-.734;
  vec2 p = vec2(left+span*uv.x,horizon+row*viewHeight);
  float boatX = span*uStage.x+min(.5*openWidth,max(118.,openWidth*.219));
  boatX += (24.*sin(.071*uTime)-22.*uMouse.x)*smoothstep(320.,980.,openWidth);
  vec2 ship = vec2(left+boatX,
                   horizon+focal*cameraHeight/boatDistance+
                   1.62*sin(1.79*uTime)+.98*cos(1.08*uTime)-6.*uMouse.y);
  vec3 col;
  if (row<=0.) col=air(vec2(p.x,horizon+row*skyHeight));
  else col=ocean(p,ship);
  vec2 v = p-ship;
  if (abs(v.x)<93. && abs(v.y+46.)<65.) col=vessel(col,v);
  fragColor = vec4(max(col-.18*max(col-.72,0.),0.),1.);
}
