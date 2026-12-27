#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform sampler2D uAtlas;
out vec4 outColor;

// Upper 2/3: baked district. Lower tiles: open water / spillways, then
// clearance over the rail deck. All three share the same 3.6:1 projection.
vec3 tile(vec2 uv, vec2 offset, vec2 size) {
  vec2 pixel = clamp(uv * size, vec2(.5), size - .5);
  return texture(uAtlas, (offset + pixel) / vec2(3456.,1440.)).rgb;
}

float hash(vec2 p) {
  vec3 v = fract(p.xyx * vec3(.1031,.1030,.0973));
  v += dot(v, v.yzx + 33.33);
  return fract((v.x + v.y) * v.z);
}

float spot(vec2 p, vec2 size) {
  vec2 u = p / size;
  return 1. - smoothstep(0.,1.,dot(u,u));
}

// Invert the original 5 km telephoto camera at a given world elevation.
// Track stations, bridge pylons and the old road are in metres.
vec2 planeAt(vec2 p, float height) {
  vec2 east = normalize(vec2(.835,-.55));
  vec2 pitch = normalize(vec2(.69,.724));
  float q = (425.-p.y)/5000.;
  float b = (q*5000. - height*(pitch.y + q*pitch.x))/(pitch.x-q*pitch.y);
  float x = p.x * (1. + (b*pitch.y - height*pitch.x)/5000.);
  return x*east + b*vec2(-east.y,east.x) - vec2(27.,178.);
}

vec3 train(vec3 rgb, vec2 rail, float dir, float phase) {
  float head = mod(phase + uTime*31.2,2640.)-1300.;
  float x = head - dir*rail.x;
  float y = rail.y+4.+dir*3.07;
  if (x < -10. || x > 156. || abs(y) > 12.) return rgb;
  float car = floor(x/21.1);
  float d = mod(x,21.1);
  float nose = 1.-smoothstep(0.,4.,x);
  float body = (1.-smoothstep(1.92,2.66,abs(y)+.72*nose))
             * smoothstep(.05,.83,d)*(1.-smoothstep(19.8,20.83,d))
             * step(0.,x)*(1.-step(7.,car));
  float skirt = (1.-smoothstep(1.52,2.24,abs(y+3.05)))
              * smoothstep(0.,.8,x)*(1.-smoothstep(146.,147.,x));
  vec3 windows = mix(vec3(.08,.17,.24),vec3(.96,.71,.37),
                     .81*step(.5,fract(d/3.1))*step(1.5,d));
  windows = mix(windows,vec3(.98,.49,.09),smoothstep(3.36,4.4,-y));
  rgb = mix(rgb, windows, skirt);
  vec3 roof = mix(vec3(1.,1.,.92),vec3(.74,.85,.9),smoothstep(170.,470.,abs(rail.x)));
  if (abs(y)<1.1 && d>6. && d<13. && car>0. && car<6.) roof=vec3(.54,.67,.74);
  if (abs(y+1.66*dir)<.41) roof=vec3(1.,.66,.22);
  if (abs(x-2.3)<.95) roof=vec3(.08,.24,.37);
  rgb=mix(rgb,roof,body);
  rgb+=vec3(.97,.73,.35)*(.36*spot(vec2(x,y),vec2(9.,8.))+.88*spot(vec2(x,y),vec2(3.2)));
  return rgb + vec3(.82,.18,.04)*spot(vec2(x-147.,y),vec2(3.));
}

vec3 channel(vec3 rgb, vec2 p, float t) {
  vec2 cell = floor(p*vec2(.58,1.26));
  float seed = hash(cell);
  float blink = smoothstep(.965,1.,sin(seed*78. + t*(2.+seed)));
  float speck = blink*smoothstep(.96,.999,hash(cell.yx+4.2));
  rgb += vec3(.48,.53,.55)*speck;
  rgb += vec3(.009,.018,.023)*sin(p.y*1.73+.24*p.x+seed*1.8-t*2.1);

  vec2 q = planeAt(p,0.)-vec2(8.,331.-mod(554.+t*7.2,1460.));
  if (abs(q.x)>32. || q.y< -14. || q.y>100.) return rgb;
  float x=abs(q.x), y=q.y;
  float wake=smoothstep(-5.,3.,y)*(1.-smoothstep(0.,91.,y));
  float edge=min((y+6.)*.61,4.+(y+6.)*.196);
  float trail=1.-smoothstep(.35,2.+.03*y,abs(x-edge+1.2*(seed-.5)));
  rgb=mix(rgb,vec3(.77,.93,1.),wake*trail*(.29+.29*sin(45.*seed-t*4.4)));
  float width=3.58*smoothstep(-9.6,-3.,y);
  float hull=(1.-smoothstep(width-.48,width+.24,x))*smoothstep(-9.,-7.,y)*(1.-smoothstep(7.,8.,y));
  vec3 boat=mix(vec3(.05,.15,.23),vec3(1.,.935,.76),1.-smoothstep(1.98,2.97,x));
  if (x<2.06 && abs(y-1.)<3.4) boat=vec3(.96,.46,.067);
  rgb=mix(rgb,boat,hull);
  return rgb+vec3(.95,.72,.35)*(.9*spot(q+vec2(0.,7.),vec2(3.1))+
         (.44+.4*cos(4.*t))*spot(q-vec2(0.,5.),vec2(3.3)));
}

// Only the spillways and spray drift in front of the far wall.
vec3 sluices(vec3 rgb, vec2 p, float mask, float t) {
  vec2 q=p-vec2(-301.,102.);
  float v=hash(floor(vec2(p.x*.75,p.y*.081-2.3*t)));
  float jet=smoothstep(.69,.94,mask);
  float ripple=sin(.43*p.y-8.7*t+37.*hash(vec2(floor(p.x),.3)));
  rgb+=vec3(.19,.22,.23)*(ripple*.53+v-.28)*jet;
  float drift=q.y+.38*q.x+3.4*sin(t*1.31+q.x*.12);
  float mist=spot(vec2(q.x,drift-8.),vec2(91.,27.))*(.15+.11*v);
  mist+=spot(q-vec2(4.+14.*sin(.31*t),-9.),vec2(152.,87.))*(.066+.029*cos(.57*t));
  return mix(rgb,vec3(.71,.95,1.),mist);
}

float beacon(vec2 d, float offset) {
  float pulse=1.-smoothstep(0.,.155,abs(fract(.46*uTime+offset)-.24));
  return pulse*.53*spot(d,vec2(7.3)) + (.32+.56*pulse)*spot(d,vec2(2.35));
}

void main() {
  float ratio=uRes.x/(3.6*uRes.y);
  vec2 visible=min(vec2(1.),vec2(ratio,1./ratio));
  vec2 uv=uLens.xy + (FlutterFragCoord().xy/uRes-.5)*visible*uLens.zw;
  vec2 p=(uv-vec2(.5,0.))*vec2(3060.,850.);
  float t=uTime;
  vec3 rgb=tile(uv,vec2(0.),vec2(3456.,960.));
  float water=tile(uv,vec2(0.,960.),vec2(1728.,480.)).r;
  if (water>.06) rgb=mix(rgb,channel(rgb,p,t),smoothstep(.06,.56,water));
  if (p.y<211. && abs(p.x+300.)<183.) rgb=sluices(rgb,p,water,t);

  if (abs(p.y-276.+p.x*.422)<40.) {
    vec2 rail=planeAt(p,19.85);
    if (abs(rail.y+4.)<16.) {
      float clear=tile(uv,vec2(1728.,960.),vec2(1728.,480.)).r;
      vec3 cars=train(train(rgb,rail,1.,1331.),rail,-1.,230.);
      rgb=mix(rgb,cars,smoothstep(.14,.87,clear));
    }
  }

  // Slow, broad shadows. The buildings and baked reflections stay still.
  float shadow=spot(p-vec2(210.+580.*sin(.035*t+.45),574.+83.*sin(.061*t)),vec2(719.,355.));
  shadow+=.82*spot(p-vec2(-710.+439.*cos(.039*t),145.-97.*sin(.032*t)),vec2(648.,241.));
  rgb=mix(rgb,vec3(.004,.098,.216),.108*shadow);
  float sun=spot(p-vec2(-220.+417.*sin(.042*t),268.),vec2(969.,383.));
  rgb+=(1.-rgb)*vec3(.044,.042,.036)*sun;

  float flash=0.;
  if (abs(p.x-122.)<25.) {
    flash=beacon(p-vec2(112.07,191.74),.22)+beacon(p-vec2(132.36,157.43),.22);
  } else if (abs(p.x+907.)<26.) {
    flash=beacon(p-vec2(-917.14,380.49),-1.26)+beacon(p-vec2(-898.12,334.71),-1.26);
  } else if (abs(p.x+550.)<38.) {
    flash=beacon(p-vec2(-566.46,719.74),-.89)+beacon(p-vec2(-537.16,652.29),-.89);
  } else if (abs(p.x-821.)<14.) {
    flash=beacon(p-vec2(820.17,563.05),1.33)+beacon(p-vec2(822.28,513.55),1.70);
  } else if (abs(p.x-624.)<12.) {
    flash=beacon(p-vec2(624.33,6.76),1.33);
  }
  rgb+=(1.-rgb)*vec3(1.,.24,.094)*flash;
  outColor=vec4(clamp(rgb,0.,1.),1.);
}
