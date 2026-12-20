#version 460 core
#include <flutter/runtime_effect.glsl>

// Backrooms. The light circuits and inverse depth share the atlas with
// the two rooms and the six seats (including their contact shadows).
uniform vec2 uRes;
uniform float time;
uniform vec4 view;
uniform float well;
uniform vec2 pan;
uniform vec3 levels;
uniform vec4 box;
uniform vec2 corner;
uniform sampler2D uAtlas;
out vec4 fragColor;

const vec2 atlasSize = vec2(2304.,4000.);
vec2 sheet(vec2 p) {
  vec2 q = (p-.5)*vec2(1440.,720.)+vec2(1152.,576.);
  q = clamp(q,vec2(.5),vec2(2303.5,1151.5));
  if (all(greaterThan(q,box.xy)) && all(lessThan(q,box.xy+box.zw))) {
    q += corner-box.xy;
  }
  return q;
}
vec4 field(vec2 q) {
  return texture(uAtlas,(q*.5+vec2(1152.*well,3200.))/atlasSize);
}
float bell(float x) { return exp(-x*x); }
float hash(vec2 p) { return fract(52.982*fract(dot(p,vec2(.06711056,.00583715)))); }

// Specks drift in a plane in front of the walls. Skip the soft edge
// and time-varying glint except in the immediate vicinity of a speck.
float dust(vec2 p, float depth, float z) {
  vec2 grid = (p+pan*(.58*depth-.038))*vec2(17.,8.5);
  grid += vec2(36.4*depth,depth*7.37-time*.067*depth);
  vec2 cell = floor(grid);
  float seed = hash(cell);
  vec2 d = fract(grid)-.5-.62*(vec2(seed,hash(cell.yx+17.))-.5);
  if (max(abs(d.x),abs(d.y))>.18 || depth<z-.03) return 0.;
  d -= vec2(.119,.067)*sin(vec2(.62,.43)*time+seed*vec2(27.,63.));
  float glint = .5+.47*sin(seed*36.+time*(.46+seed));
  return smoothstep(-.024,.03,depth-z)*glint*(.05+.33*seed)
         *exp(-dot(d,d)*mix(12500.,3700.,depth));
}

void main() {
  vec2 p = (FlutterFragCoord().xy/uRes-.5)*view.zw;
  float a = .0026*sin(.277*time)+.0009*sin(.69*time);
  p = mat2(1.,a*2.,-a*.5,1.)*p;
  p *= 1.+.004*sin(.36*time)+.0014*sin(.66*time);
  p += view.xy+pan*.69;
  vec2 sky = p;
  p += pan*(.58*field(sheet(p)).a-.038);
  vec2 q = sheet(p);
  vec4 mask = field(q);
  vec3 c = texture(uAtlas,(q+vec2(0.,1600.*well))/atlasSize).rgb;
  // Flutter uploads premultiplied samples. Alpha holds inverse depth.
  vec3 circuits = max(vec3(0.),mask.rgb/max(.1,mask.a)-.014);
  float zone=dot(circuits,vec3(1));
  circuits/=max(.12,zone);
  float t=time;
  float modulation=0.;
  float dist=1.-smoothstep(.36,.66,mask.a);
  float haze=0.;
  if(well>.5){
    vec3 front=normalize(vec3(sin(.66),-.428,cos(.66)));
    vec3 side=vec3(cos(.66),0.,-sin(.66)),up=cross(front,side);
    vec2 uv=(p-.5)*vec2(1.,-.5);
    vec3 ray=front*.383+((side-.008*up)*uv.x+(up+.008*side)*uv.y)*(1.+.046*dot(uv,uv));
    float farWall=53.92/max(.0001,ray.z);
    float nearWall=6.43/max(.0001,-ray.x);
    vec3 hit=vec3(1.03,1.29,2.48)+min(farWall,nearWall)*ray;
    float level=floor((hit.y+.26)/3.16);
    float bay=floor(((nearWall<farWall?hit.z:hit.x)+5.4)/6.6);
    float line=5.-mod(t*2.12+4.,37.);
    float wave=bell((level-line)/1.76);
    float grid=level*1.937+bay*.747;
    float rangeToRooms=min(farWall,nearWall)*length(ray);
    float presence=smoothstep(.13,.46,c.g)*(1.-smoothstep(63.,108.,rangeToRooms));
    float plane=clamp((hit.y+.27)/3.16,-29.,20.);
    float frontier=bell((plane-line)/2.05)*dist;
    float gone=1.-smoothstep(.24,.44,mask.a);
    haze=gone*(1.-smoothstep(.10,.27,c.g));
    float oscillate=sin(t*.46+grid)*.055+.067*sin(t*.87+.76*grid);
    float circuit=.5+.5*sin(t*1.04+grid*2.32+.32*sin(t*2.));
    float gap=smoothstep(.79,.995,circuit)*.46;
    float swing=sin(t*.48+p.y*7.21-p.x*13.6);
    modulation=dist*(.235*wave+.038*swing+oscillate-gap)*presence;
    float fog=bell((p.y-.763+p.x*.12)/.234)*dist;
    c+=vec3(.017,.025,.034)*fog*(.78+.16*sin(t*.63+p.y*11.+p.x*6.));
    c+=vec3(.026,.023,.009)*frontier*smoothstep(.14,.38,c.g);
  }else{
    float neon=bell((p.x-.324)/.094)*bell((p.y-.129)/.175);
    float ballast=.46+.16*sin(t*1.33)+.12*cos(t*2.69)+.08*sin(t*6.25)+.21*cos(t*.928);
    c+=vec3(1.,.947,.691)*neon*(.023+ballast*.087);
    float reach=bell((p.x-.37)/.114)*bell((p.y-.422)/.186);
    float skip=bell((mod(t+7.,14.5)-8.77)/.592);
    c+=vec3(.035,.031,.024)*reach*sin(t*.92);
    modulation-=.52*reach*skip;
    float tower=bell((p.x-.812)/.068)*bell((p.y-.62)/.27);
    modulation+=tower*sin(t*.67)*.08;
  }
  float l=dot(circuits,levels);
  float mul=mix(1.,l,smoothstep(.05,.82,zone));
  mul=mix(mul,max(.1,mul*.34+.66),haze);
  float room=max(0.,mul*(1.+modulation));
  vec3 blue=vec3(.011,.016,.019);
  vec3 low=blue+vec3(.032,.049,.053)*c.g;
  c=low*(1.-min(1.,room))+c*max(room,0.);
  float grain = hash(FlutterFragCoord().xy+floor(t*12.)*vec2(.31,3.7))-.5;
  c += grain*.045*(.52+.48*smoothstep(.06,.48,c.g));
  c += vec3(1.,.925,.703)*l*(dust(sky,.61,mask.a)+dust(sky,.88,mask.a));
  fragColor = vec4(clamp(c,0.,1.),1.);
}
