#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uAlternate;
uniform sampler2D uAtlas;
out vec4 outColor;

// Coordinates in the 3600 x 1000 film gate. The atlas holds two views,
// their half-size occlusion passes and the two projected freighter sprites.
const vec2 atlasSize = vec2(3600., 2880.);

vec3 train(vec3 bg, vec2 xz, float direction, float head, bool roof) {
  float d = (head - xz.x) * direction;
  if (d < 0. || d > 321.2 || xz.y < 0. || xz.y > 7.) return bg;
  float car = mod(d, 29.2);
  if (car > 28.7 || (d < 5. && xz.y > 3.4 + d*.72)) return bg;
  vec3 col = roof ? vec3(.69,.59,.48) : vec3(.77,.8,.78);
  if (xz.y < 1.4) col = vec3(.16,.21,.25);
  if (abs(xz.y - 2.5) < .7) {
    col = direction > 0. ? vec3(.69,.31,.19) : vec3(.29,.56,.62);
  }
  if (xz.y > 3.8 && xz.y < 6. && mod(car - 2., 4.31) < 3.) {
    col = roof ? vec3(.99,.78,.46) : vec3(.18,.29,.36);
  }
  if (d < 2.) col = vec3(1.,.92,.71);
  if (d > 318.) col = vec3(.86,.25,.13);
  return col;
}

vec3 elevator(vec3 bg, vec2 p, vec4 shaft, bool roof) {
  float w = shaft.z;
  float dx = p.x - shaft.x;
  if (abs(dx) > .43*w || p.y < shaft.y || p.y > 676.) return bg;
  float lane = sign(dx);
  dx = abs(abs(dx) - w*.243);
  float h = mix(shaft.y+8.,651., .5+.5*lane*sin(.064*uTime-.57+shaft.w));
  float z = p.y - h;
  if (z > 23. && abs(dx-.084*w)<.32) return bg*.72;
  if (dx > w*.153 || z < 0. || z > 23.) return bg;
  float floorZ = mod(z,11.);
  vec3 cab = lane > 0. ? vec3(.75,.50,.26) : vec3(.76,.78,.72);
  if (floorZ < 1. || dx > w*.14) cab = vec3(.16,.22,.27);
  if (abs(floorZ-6.8) < 1.68) cab = roof ? vec3(.87,.65,.37) : vec3(.11,.17,.22);
  if (floorZ > 10.) cab = vec3(.89,.82,.7);
  return cab;
}

void main() {
  vec2 uv = uLens.xy + (FlutterFragCoord().xy/uRes-.5)*uLens.zw;
  vec2 p = (uv - vec2(.5,0.))*vec2(3600.,1000.);
  bool roof = uAlternate > .5;
  vec2 base = clamp(uv*vec2(3600.,1000.),vec2(.6),vec2(3599.4,999.4));
  vec3 rgb = texture(uAtlas,(base+vec2(0.,uAlternate*1000.))/atlasSize).rgb;
  if (p.y < 933.) {
    vec2 occ = texture(uAtlas,(vec2(uAlternate*1800.,2000.)+base*.5)/atlasSize).rg;
    // Unproject once using the same pinhole and world axes as the city bake.
    float f = roof ? 1280. : 4024.;
    float cy = roof ? 483. : 528.;
    float q = roof ? -.365 : .236;
    float r = roof ? .287 : -.288;
    float b = inversesqrt(1.+q*q), a = q*b;
    float c = inversesqrt(1.+r*r), d = c*r;
    vec3 eye = roof ? vec3(300.,-1180.,58.) : vec3(-a*c*4650.,-b*c*4650.,341.-d*4650.);
    vec2 v = vec2(p.x,cy-p.y)/f;
    vec3 ray = vec3(a*(c-d*v.y)+b*v.x,b*(c-d*v.y)-a*v.x,d+c*v.y);
    if (occ.r < .99 && p.y < 525.) {
      // Transform the moving ship back to its reference plane at time zero.
      float depth = ((roof ? 52. : 110.)-eye.y)/ray.y;
      float x = eye.x + ray.x*depth;
      float dx = x + 60. - (mod(x+60.-uTime*8.16+1655.,3310.)-1655.);
      float den = depth-a*c*dx;
      vec2 s = vec2(p.x*depth-b*dx*f, (p.y-cy)*depth-a*d*dx*f)/den;
      s += vec2(600.,cy-20.);
      if (!roof) {
        float wake = 1.-smoothstep(671.,680.,eye.z+depth*ray.z);
        s.y += .8*wake*sin(.11*s.x+uTime*1.5);
      }
      if (s.x>1. && s.x<1099. && s.y>1. && s.y<359.) {
        vec4 ship = texture(uAtlas,(vec2(10.+1200.*uAlternate,2510.)+s)/atlasSize);
        rgb += (ship.rgb - ship.a*rgb)*(1.-occ.r);
      }
    }
    if (occ.g < .99) {
      vec2 at = eye.xz + ray.xz*((-38.3-eye.y)/ray.y);
      vec3 col = rgb;
      if (at.x < -800.) {
        col = elevator(col,at,vec4(-1157.,276.,31.,2.96),roof);
      } else if (at.x < 0.) {
        col = elevator(col,at,vec4(-460.,54.,34.,0.),roof);
      } else if (at.x < 970.) {
        col = elevator(col,at,vec4(747.,449.,23.,1.48),roof);
      } else {
        col = elevator(col,at,vec4(1185.,55.,36.,4.44),roof);
      }
      if (p.y>405. && p.y<685. && at.x> -842. && at.x<982.) {
        float k = (at.x+460.)/65.;
        float y = -41.-3.*cos(at.x/336.)-10.*exp(-k*k);
        for (int i=0;i<2;i++) {
          float dir = i==0 ? 1. : -1.;
          vec2 pos = eye.xz+ray.xz*((y+dir*3.08-2.42-eye.y)/ray.y);
          pos.y -= 326.-32.*sin(pos.x/584.);
          float head = i==0 ? mod(uTime*44.+1190.,2930.)-1200. : 1420.-mod(uTime*38.+714.,3190.);
          if (pos.x>-794. && pos.x<942.) col = train(col,pos,dir,head,roof);
        }
      }
      rgb = mix(col,rgb,occ.g);
    }
  }
  outColor = vec4(rgb,1.);
}
