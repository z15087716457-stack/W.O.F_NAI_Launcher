#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uInside;
uniform vec2 uMouse;
uniform sampler2D uAtlas;
out vec4 fragColor;

// The 2:1 camera has a sixth of a frame in reserve on either side.
// City alpha stores logarithmic depth in [128,255] to survive premultiplication.
const vec2 atlas = vec2(2048.,2880.);
float g(float x) { return exp(-x*x); }
vec4 sampleLayer(vec2 p, vec2 origin, vec2 size) {
  vec2 uv = p * vec2(.75,1.) + vec2(.125,0.);
  return texture(uAtlas,(origin+clamp(uv*size,vec2(.5),size-.5))/atlas);
}
vec4 field(vec2 p) {
  vec4 n=texture(uAtlas,(vec2(1789.,2287.)+fract(p)*256.)/atlas);
  return vec4(n.rgb/max(.49,n.a),2.*n.a-1.);
}

// Project the far and middle lanterns through the city depth before
// compositing the foreground. Each sheet wraps beyond the upper eaves.
vec4 lights(vec2 p, float z, vec4 wind, float flicker) {
  float t=uTime;
  if(uInside>.5) p.x=(p.x-.2375)/.82+.3205;
  // Only low frequencies move whole lanterns; a normal map would shear them.
  vec2 flow=sin(p.yx*vec2(17.,21.)+t*vec2(.31,.18))+.4*(wind.bb-.5);
  float x=.75*p.x+.125;
  float y=(p.y+.175)/1.4;
  vec2 farUV=vec2(x+.003*sin(t*.19)+flow.x*.0023,fract(y+t*.00197+flow.y*.00055));
  vec2 midUV=vec2(x-.005*sin(t*.26)+flow.y*.0028,fract(y+t*.00328+flow.x*.0012));
  vec2 limit=vec2(1240.,672.);
  vec4 a=texture(uAtlas,(vec2(0.,1536.)+clamp(farUV*limit,vec2(.5),limit-.5))/atlas);
  vec4 b=texture(uAtlas,(vec2(0.,2208.)+clamp(midUV*limit,vec2(.5),limit-.5))/atlas);
  vec4 glow=a*smoothstep(.53,.795,z)+b*smoothstep(.308,.554,z);
  vec2 orb=mix(vec2(.412,.168),vec2(.489,.315),uInside);
  float moon=length((p-orb)*vec2(2.,1.));
  float trans=smoothstep(.057,.167,moon)*mix(.31,1.,smoothstep(.02,.35,p.y));
  return glow*vec4(1.12,.89,.72,1.)*trans*(.73+.47*flicker)*(1.-uInside*.67);
}

float hash(vec2 p) {
  vec3 q=fract(p.xyx*vec3(.1241,.1331,.1422));
  q+=dot(q,q.yzx+42.73);
  return fract((q.x+q.y)*q.z);
}
float rain(vec2 p,vec2 grid,float dt,float sl) {
  p.x-=sl*p.y;
  vec2 c=p*grid;
  float col=hash(vec2(floor(c.x),grid.y));
  c.y-=dt*(.83+col*.34)+172.7*col;
  float ph=hash(floor(c));
  vec2 v=fract(c)-.5;
  return max(0.,1.-abs(v.x)*11.)*g(8.*v.y)*smoothstep(.18,.98,ph);
}

void main() {
  float t=uTime;
  vec2 p=uLens.xy+(FlutterFragCoord().xy/uRes-.5)*uLens.zw;
  vec2 m=p+uMouse*vec2(.0009,.0007);
  vec4 n=field(m*vec2(1.14,1.96)+vec2(-t*.011,t*.001));
  vec4 n2=field(m*vec2(.53,1.26)+vec2(-t*.005,-t*.003));
  vec4 plate=uInside>.5
    ? sampleLayer(m,vec2(1280.,1536.),vec2(768.,288.))
    : sampleLayer(m,vec2(0.),vec2(2048.,768.));
  float depth=2.*plate.a-1.;
  vec3 c=plate.rgb/max(.49,plate.a);
  float warm=smoothstep(.046,.65,c.r-c.b);
  float w=field(p*vec2(3.34,3.79)+vec2(t*.061,.022*t)).a;
  c+=warm*c*(w-.48)*.32;
  float halo=smoothstep(.27,.78,n2.a*.46+n.a*.54);
  vec4 light=lights(p,depth,n,w);

  if(uInside<.5) {
    float valley=smoothstep(.51,.97,m.y)*g((m.x-.51)*4.1);
    float peaks=g((m.y-.39)*8.);
    float veil=(.022+.092*peaks+.17*valley)*smoothstep(.21,.61,depth);
    c=mix(c,vec3(.38,.60,.78)+.14*valley,halo*veil);
    c+=vec3(.067,.079,.092)*smoothstep(.43,.79,n.w)*smoothstep(.46,.93,depth);
    float crests=smoothstep(.24,.62,n.a*.73+n2.g*.29);
    c+=vec3(.051,.084,.119)*crests*g((m.y-.83)*11.)*g((m.x-.49)*7.);
    c*=vec3(.979,.991,1.024);
    c=max(vec3(.014,.019,.037),c*1.043-vec3(.017,.021,.029));
    c*=1.-.087*halo*g((m.y-.17)*10.);
    c-=.33*max(vec3(0.),c-.76);
    c=c*(1.-min(light.a,1.))+light.rgb;
  } else {
    vec2 fg=p+uMouse*vec2(.0086,.0073);
    float v=smoothstep(.47,.92,fg.y)*smoothstep(.25,.47,fg.x);
    vec2 rip=field(fg*vec2(3.37,16.63)+vec2(-.049,.6)*t).xy-.5;
    fg+=rip*vec2(.0013,.0019)*v;
    float tassel=g((fg.x-.245)*48.)*g((fg.y-.487)*11.);
    fg.x+=.0038*tassel*(sin(t*2.02-.9)+.39*sin(3.77*t+fg.y*19.));
    c=mix(c,vec3(.315,.455,.65),.08+.169*halo)*(1.-min(light.a,1.))+light.rgb;
    vec4 o=sampleLayer(fg,vec2(0.,768.),vec2(2048.,768.));
    if(o.a<1.) {
      float streak=.245*rain(m,vec2(165.,6.8),5.8*t,-.043)
        +.18*rain(m+.52,vec2(219.,8.96),6.8*t,-.042)
        +.164*rain(m+.97,vec2(114.,3.79),5.7*t,-.052);
      c+=vec3(.71,.83,1.)*streak;
    }
    c=c*(1.-o.a)+o.rgb;
    float twitch=.025*sin(5.51*t)+.016*sin(7.85*t+.31)+.02*sin(1.97*t);
    vec2 dist=(p-vec2(.2516,.238))*vec2(2.,1.);
    float pool=g(length(dist*vec2(1.,.82))*5.);
    float flare=g(length(dist*vec2(1.,.94))*3.);
    float nextLamp=g(length((p-vec2(.537,.35))*vec2(2.,1.))*8.);
    c+=vec3(.97,.394,.083)*((pool*.16+flare*.074)*(1.+twitch*2.)+nextLamp*.109*(1.+.034*cos(t*5.)));
    c+=o.rgb*(twitch*(pool+.22)*smoothstep(.12,.66,c.x));
    c+=vec3(.078,.127,.17)*(n2.a*.44+n.a*.56)*smoothstep(.37,.73,fg.x)*g((fg.y-.5)*7.);
    c+=vec3(.038,.067,.106)*g((p.y-.891+.496*p.x)*17.)*g((p.x-.52)*4.)*halo;
  }
  fragColor=vec4(clamp(c,0.,1.),1.);
}
