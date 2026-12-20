#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform vec2 uMouse;
uniform sampler2D uAtlas;
out vec4 fragColor;

// All layers share the same camera, with the sea horizon at y = 700.
// Top to bottom: extended sky, catenary, wisps, carriages and wave fields.
const vec2 atlas = vec2(2560., 1440.);
const float H = 700.;
const float focal = 1280.;
const float eye = 1.56;
const float D = .867199; // cos(atan(735 / 1280))
const float B = D * 735. / focal;

float glow(float x) { return exp(-x*x); }
float grain(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * vec3(.1099,.1261,.1379));
  q += dot(q,q.zyx+33.33);
  return fract((q.x+q.y)*q.z);
}

// Each periodic tile has a two-texel gutter. Recover the packed fourth
// component after sampling Flutter's premultiplied texture.
vec4 waves(vec2 p, vec2 origin, float size) {
  vec4 v = texture(uAtlas,(origin + fract(p)*size)/atlas);
  return vec4(v.rgb / max(v.a,.5) - .5, (v.a-.502)/.49-.5);
}

vec3 air(vec2 p) {
  float t = uTime;
  float a = clamp((H-p.y)*.0018,0.,1.);
  vec2 q = p;
  vec2 eddy = waves(p*vec2(.00043,.00077)+vec2(.015,-.019)*t,vec2(2404.,1244.),32.).ba;
  q.x -= sin(.032*t)*36.*(.35+smoothstep(.18,1.,a)) + a*3.8*sin(.197*t+p.y*.012);
  q.y += a*(5.2*sin(.058*t)+2.25*sin(p.x*.013+.16*t));
  q += a*eddy*6.3;
  vec2 pos = (q+vec2(600.,80.))*vec2(.8,576./780.);
  vec3 c = texture(uAtlas,clamp(pos,vec2(.5),vec2(2559.5,575.5))/atlas).rgb;
  vec2 w = p+vec2(800.-132.*sin(t*.043)+uMouse.x*11.,20.+3.8*sin(t*.16+6.*a));
  vec2 mist = clamp((w+eddy*5.)*(4./9.),vec2(.5),vec2(1599.5,319.5));
  vec4 edge = texture(uAtlas,(vec2(0.,980.)+mist)/atlas)*smoothstep(0.,20.,w.y);
  return c*(1.-edge.a)+edge.rgb;
}

vec4 paintCar(vec2 uv, float z) {
  vec4 nearCar = texture(uAtlas,(vec2(1600.,980.) + uv*.25)/atlas);
  vec4 farCar = texture(uAtlas,(vec2(1600.,1304.) + uv*.10)/atlas);
  return mix(nearCar,farCar,smoothstep(52.,135.,z*uLens.w*650./uRes.y));
}

// Intersect the camera ray with the track and the end face in world space.
// For a reflection, use the same train with the camera below sea level.
vec4 route(vec2 p, bool mirror, float tail) {
  float dist = p.x-265.;
  if (dist<0.) return vec4(0.);
  float trackH = H+dist*.029408;
  float ry = mirror ? 2.*trackH-p.y : p.y;
  vec2 rail = clamp(vec2(p.x-200.,ry-398.),vec2(.5),vec2(2399.5,403.5));
  vec2 railUV = (vec2(0.,576.)+rail)/atlas;
  vec4 a = texture(uAtlas,railUV);
  // Only the thin overhead wires need a wider filter as the camera zooms out.
  float offset = trackH-ry;
  if (offset > .078*dist && offset < .166*dist && rail.y > 2.) {
    vec2 dy = vec2(0.,min(1.5,330.*uLens.w/uRes.y)/atlas.y);
    a = (a+texture(uAtlas,railUV+dy)+texture(uAtlas,railUV-dy))/3.;
  }
  if (dist<135. || ry<486. || tail>=260.) return a;
  float z = (67900.-1920./D)/dist;
  float meter = (z+1.5*B-tail)/D;
  float rise = (mirror ? p.y-H : H-p.y)/focal;
  float altitude = mirror ? -eye : eye;
  float he = rise*z + altitude;
  vec4 b = vec4(0.);
  if (meter>0. && meter<79.6 && he>.12 && he<6.3) {
    float cell = floor(meter*.05);
    float m = meter-cell*20.;
    vec2 uv = vec2(2024.-100.*m,630.-100.*he+640.*mod(cell,2.));
    b = paintCar(uv,z);
    float strip = glow((he-4.66)*16.);
    float glass = glow((he-2.99)*2.65);
    float shine = glow((m-10.-7.*sin(2.6*cell+uTime*.82))*.64);
    b.rgb += vec3(.75,.83,1.)*b.a*shine*(.59*strip+.16*glass);
    b.rgb += vec3(.18,.27,.31)*b.a*glass*glow((p.x-908.)/83.);
  } else if (meter<=0. && tail>27.) {
    z = (tail-D*B*67900./focal)/(D*D-D*B*(p.x-1000.)/focal);
    float d = (z-tail)/B;
    he = rise*z + altitude;
    if (abs(d)<1.55 && he>.21 && he<5.17) {
      b = paintCar(vec2(2214.+100.*d,630.-100.*he),z);
      float r = length(vec2(abs(d)-1.06,he-2.43));
      b.rgb += vec3(1.,.14,.02)*(.68*glow(3.7*r)+.67*glow(8.*r));
    }
  }
  if (mirror) b.rgb *= .83;
  b.rgb = mix(b.rgb,vec3(.61,.85,.95)*b.a,smoothstep(80.,347.,z)*.83);
  b *= 1.-smoothstep(183.,260.,tail);
  return a*(1.-b.a)+b;
}

vec3 water(vec2 p,float tail) {
  float t = uTime;
  float h = p.y-H;
  float s = clamp(h/345.,0.,1.);
  vec2 pos = eye*vec2(p.x-1000.,focal)/(h+.4);
  vec2 wind = vec2(.089,-.328)*t;
  // Suppress high frequencies where many metres fall into one pixel.
  vec2 fine = vec2(2204.,984.), mid = vec2(2204.,1244.), low = vec2(2336.,1244.);
  vec4 n0 = waves((pos+wind)*.078,mid,128.)*smoothstep(7.,115.,h);
  vec4 n1 = waves((pos+vec2(-.3,.22)*t)*.218,fine,256.)*smoothstep(30.,173.,h);
  vec4 n2 = waves((pos+vec2(.063,-.17)*t)*.479+vec2(.032,.021)*n1.ba,mid,128.)*smoothstep(48.,193.,h);
  vec4 n3 = waves((pos.yx+vec2(.126,-.069)*t)*.792+.05*n1.gb,low,64.)*smoothstep(69.,218.,h);
  vec2 n = n0.rg+.62*n1.rg+.41*n2.rg+.36*n3.gr;
  float chop = n.y+.29*n0.a+.19*n1.b;
  vec2 g = p+vec2((9.+16.*s)*n.x+9.*(p.x/1000.-1.)*n.y,(6.+97.*pow(s,1.24))*chop);
  vec2 imagePoint = mix(p,g,vec2(.62,.42+.12*s));
  float floorAt = H+max(0.,imagePoint.x-265.)*.029408;
  vec3 sky = air(vec2(g.x,min(H,H-(g.y-H)*1.14)));
  vec3 tint = mix(vec3(.03,.48,.70),vec3(.018,.66,.74),smoothstep(.13,.97,s));
  tint += vec3(.24,.22,.18)*glow((p.x-390.)*.0022);
  vec3 c = mix(tint,sky,clamp(.77-.61*s+.46*chop,.10,.95));
  c = mix(c,vec3(.028,.473,.686),.74*glow(h*.056));
  c += vec3(.41,.37,.29)*(.17*n0.a+.16*n1.b+.106*n2.a+.39*n.y+.105*n3.a);
  float below = smoothstep(floorAt-2.,floorAt+1.,p.y);
  if (below>0.) {
    vec4 ref = route(imagePoint,true,tail);
    c = mix(c,ref.rgb+vec3(.017,.076,.102)*ref.a+c*(1.-ref.a),below*(.93-.35*s));
  }
  c *= 1.-.46*glow((p.y-floorAt-2.)/(3.+max(0.,p.x-265.)*.004))*smoothstep(290.,610.,p.x);
  if (s>.48) {
    float shoal = waves(pos*.108+vec2(.01,.08)*n1.ar,low,64.).b;
    c += vec3(.124,.098,.063)*smoothstep(.48,1.12,s)*(.9+shoal+.27*n.y);
    vec2 f = pos*.092+n0.br*.018+n1.gb*.009+wind*.025;
    float l0 = waves(f,mid,128.).r;
    float l1 = waves(f+.015*n3.rg+.006*n2.rg,mid,128.).r;
    c += vec3(.22,.17,.14)*smoothstep(.52,1.,s)*glow((.5*(l0+l1)-.03)*16.);
  }
  float pr = glow((p.x-391.)/(177.+209.*s));
  float sun = glow(length(n-vec2(-.117-.11*s,.16+s*.11))*14.);
  c += .41*sun*pr;
  float surf = glow((p.y-floorAt-4.)/(1.1+.0025*max(0.,p.x-265.)))*smoothstep(585.,1615.,p.x);
  c += vec3(1.,1.,.96)*surf*smoothstep(-.13,.35,n2.y+2.44*n1.a+n0.a)*.6;
  float crest = 1.-smoothstep(.01,.118,length(n-vec2(-.25-.2*s,.24+s*.17)));
  float glint = glow((p.x-371.)/(226.+280.*s));
  return c+vec3(1.,1.,.98)*(crest*glint*1.95+.08*glint*(.8+n.x));
}

void main() {
  vec2 uv = FlutterFragCoord().xy/uRes;
  vec2 p = (uLens.xy+(uv-.5)*uLens.zw)*vec2(2000.,1000.);
  float z = mod(100.3+uTime*D*2.24,213.)-46.;
  float a = max(0.,z-96.);
  float tail = z+.019*a*a;
  vec3 c;
  if (p.y<H) c = air(p);
  else c = water(p,tail);
  if (p.y>398. && p.y<800.) {
    vec4 r = route(p,false,tail);
    c = c*(1.-r.a)+r.rgb;
  }
  float shine = glow(length((p-vec2(139.,280.))/vec2(610.,724.)));
  c = mix(c,vec3(.95,1.,1.),.072*shine);
  c += vec3(.011,.008,.008)*glow((p.x-316.)*.004);
  // Keep the sunlit folds legible through the shared bloom pass.
  c -= .22*max(c-.79,vec3(0.));
  c += .013*(grain(FlutterFragCoord().xy)-.5);
  fragColor = vec4(clamp(c,0.,1.),1.);
}
