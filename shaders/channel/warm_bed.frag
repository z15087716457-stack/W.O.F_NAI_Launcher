#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uAlternate;
uniform sampler2D uAtlas;
out vec4 outColor;

// In 3600 x 2900 film units: two stacked exposures, half-scale surface
// maps side by side, then two crops with three phases of the filament mesh.
const vec2 atlasSize = vec2(3600., 2900.);
const float tau = 6.283185307;
float bell(float x) { return exp(-x*x); }
float elapsed(float t) { return mod(uTime - t + 9., 18.) - 9.; }
float beat(float at, float duration) { return bell(elapsed(at)/duration); }
vec3 exposure(vec2 p) {
  vec2 film = clamp(p,vec2(1.2),vec2(3598.8,998.8));
  return texture(uAtlas, (film + vec2(0.,1000.*uAlternate))/atlasSize).rgb;
}

void main() {
  vec2 uv = uLens.xy + (FlutterFragCoord().xy/uRes-.5)*uLens.zw;
  // q is in the original camera gate. Wider displays see the extended plain.
  vec2 q = vec2((uv.x-.5)*3.6/1.83+.5,uv.y);
  bool below = uAlternate > .5;
  float t = mod(uTime,18.)*tau/18.;
  float breath = sin(2.*t + q.y*3.51858 + .45*cos(8.*q.x));
  float center = below ? .40 : .65;
  float unfurl = beat(4.76 + abs(q.x-center)*4.9 + .24*sin(53.*q.x),1.34);
  // Camera ray in metres, with horizontal axes pointing right and forward.
  float f = below ? 1.002 : 1.42;
  float tilt = below ? .329 : .119;
  vec2 cs = vec2(cos(tilt),sin(tilt));
  float h = below ? 62. : 107.;
  vec2 foot = below ? vec2(-436.,1095.) : vec2(323.,3020.);
  float y = (.5-q.y)/f;
  vec3 ray = vec3((q.x-.5)*1.83/f,cs.x-y*cs.y,cs.y+y*cs.x);
  vec2 swell = vec2(0.);
  if (ray.z < -.006) {
    // Travel time is radial. The near camera feels the same wave sooner.
    float depth = -h/ray.z;
    vec2 xy = ray.xy*depth;
    float r = length(xy-foot);
    float cover = smoothstep(245.,600.,r)*(1.-smoothstep(3500.,4800.,r))
                * smoothstep(0.,.042,-ray.z);
    float dt = elapsed(5.46+r/282.);
    float mound = bell(dt/.72)-.51*bell((dt-1.18));
    float slope = bell((dt-.34)/.56)-bell((dt+.46)/.55);
    float drift = sin(dot(xy,vec2(.006,.007))+2.*t);
    float stretch = sin(dot(xy,vec2(-.0068,.009))-3.*t);
    swell = vec2(slope+.095*drift+.05*stretch,mound)*cover;
    float lift = (4.18*mound+.83*drift+.4*stretch)*cover*(below?.71:1.);
    lift *= 1.-smoothstep(.955,1.,q.y);
    q += vec2((q.x-.5)*cs.y, f*cs.x+(.5-q.y)*cs.y)*lift/depth;
  }
  float height = clamp(((below?.904:.722)-q.y)/(below?.802:.468),0.,1.15);
  if (height>0.) {
    float fringe = smoothstep(.695,.986,height);
    float axis = mix(below?.271:.584,below?.394:.655,smoothstep(0.,1.,height));
    float dx = q.x-axis;
    float strain = beat(.88+3.85*height,.78)-.38*beat(1.82+3.85*height,.84);
    float ripple = sin(3.*t+q.x*79.+q.y*11.)+.52*sin(6.*t+116.*q.x);
    vec2 shift = vec2(dx*mix(.0065*breath+.033*strain,.014*unfurl+.005*breath,fringe)
                 +.0013*breath*height,-.0028*breath*height-.0027*strain);
    shift += fringe*vec2(.00149*ripple,-.009*unfurl+.00143*sin(3.*t+43.*q.x)+.0012*ripple);
    q -= shift*vec2(1.,below?1.54:1.)*(1.-smoothstep(.21,.56,abs(dx)))*smoothstep(.016,.21,height);
  }
  vec2 film = vec2(1800.+(q.x-.5)*1830.,1000.*q.y);
  vec3 c = exposure(film);
  vec2 cell = clamp(film*.5,vec2(1.5),vec2(1798.5,498.5));
  vec3 m = texture(uAtlas,(cell+vec2(uAlternate*1800.,2000.))/atlasSize).rgb;
  // R is the material. G is either camera depth or the surface vessel field.
  // B is the local pore mask on the column and arc length on a polyp.
  float land = smoothstep(.858,.977,m.r);
  float stalk = 1.-smoothstep(.074,.157,abs(m.r-.3333));
  float tuft = 1.-smoothstep(.063,.167,abs(m.r-.6667));
  float z = ray.z*((below?450.:2350.)+1520.*m.g)+h;
  float rz = clamp(z*.00115,0.,1.);
  vec3 shade = vec3(.245,.112,.048)*swell.x+vec3(.045,-.064,-.046)*swell.y;
  shade -= vec3(.075,.177,.113)*m.g*(max(0.,swell.y)+.19*breath);
  c += land*(shade+.065*sin(2.*t+4.)*vec3(.39,.37,.32))*(.34+c.r*.58);
  if (stalk>.02) {
    float front = beat(.85+3.82*rz+.22*sin(q.x*68.+rz*1.6),.74);
    float hot = .83*front-.30*beat(2.03+3.81*rz,.92)+.1*breath;
    if (m.b>.12) {
      float closeUp = beat(1.26+3.56*rz+.32*sin(uv.x*96.),.95);
      vec3 tissue = .5*(exposure(film+vec2(9.33,0.))+exposure(film-vec2(9.33,0.)));
      c = mix(c,tissue,closeUp*stalk*smoothstep(.12,.75,m.b)*.93);
    }
    c += stalk*hot*vec3(.3,.078,.047)*(.32+.67*smoothstep(.084,.83,c.r))*smoothstep(.01,.12,c.r);
    c += stalk*vec3(.052,.009,.007)*unfurl*smoothstep(650.,850.,z);
  }
  float petal = tuft*smoothstep(.18,.94,c.r)*(.39+.71*m.b);
  float sweep = sin(q.x*62.+sin(q.y*140.)+3.*t);
  c += petal*(unfurl*vec3(.156,.109,.042)+vec3(.04,.016,.003)*sweep+vec3(.035,.012,0.)*breath);
  c += (tuft+stalk)*vec3(.074,.009,.004)*unfurl*smoothstep(.12,.28,c.r)*(1.-smoothstep(.23,.92,c.r));
  float glow = bell((q.x-center)/(below?.287:.218))*bell((q.y-(below?.14:.253))/.114);
  c += vec3(.145,.032,.009)*glow*(.23+unfurl)*(1.-.46*smoothstep(.048,.22,m.r));
  if (film.y<398. && abs(film.x-1800.)<896.) {
    vec2 tip = vec2(film.x-900.+1.8*sweep,clamp(film.y,2.,398.));
    vec3 poses = texture(uAtlas,(tip+vec2(1800.*uAlternate,2500.))/atlasSize).rgb;
    float amount = clamp(unfurl+.085*sweep,0.,1.);
    float light = mix(mix(poses.r,poses.g,smoothstep(0.,.47,amount)),poses.b,smoothstep(.47,1.,amount));
    c += light*vec3(1.,.41,.17)*(.29+.57*unfurl+.075*sweep);
  }
  outColor = vec4(c,1.);
}
