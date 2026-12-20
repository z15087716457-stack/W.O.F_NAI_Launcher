#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform sampler2D uAtlas;
out vec4 fragColor;

// District Zero. The top 2048 x 1024 texels hold the neutral lighting
// projected from the reference camera, including 6% overscan. Below are
// the isolated gallery light response, rain exposure and scalar noise.
const vec2 atlas = vec2(2048.,1536.);
const float focal = 2.06;
const float eye = 1.37;
const float curb = .235;
const vec2 axisA = vec2(-.6427876,.7660444);
const vec2 axisB = vec2(.7660444,.6427876);

float bell(float x) { return exp(-x*x); }
vec2 localXZ(vec2 v) { return vec2(dot(v,axisA), dot(v,axisB)); }

float noiseAt(vec2 x) {
  vec2 st = mod(x+128.,511.)+.5;
  return texture(uAtlas,(vec2(1536.,1024.)+st)/atlas).r;
}

// Reproject the gallery in metres to find the active floor and window bay.
vec3 passingLight(vec2 uv, vec2 hit, float height) {
  vec2 p = clamp(uv-vec2(720.,0.),vec2(.5),vec2(1023.5,511.5));
  vec3 response = texture(uAtlas,(p+vec2(0.,1024.))/atlas).rgb;
  float row = floor((height-10.39)/4.94);
  float bay = floor((hit.x-.72)/.79);
  float sweep = fract(.045*uTime+.32*row+.129)*59.-5.;
  float level = bell((sweep-bay)*.438)+.044*sin(.65*uTime+bay*1.67);
  return response*(level/1.3);
}

// Mist is densest where the street opens into the lit lobby. Vary the
// scattering around the mean stored in the light map, in both directions.
vec3 mist(vec2 p) {
  vec2 a = p*vec2(4.65,12.)+vec2(-.138,.017)*uTime;
  float swirl = noiseAt(a*.615+31.);
  a += .85*swirl;
  float air = .50*noiseAt(a)+.25*noiseAt(a*2.2+5.5)+
              .16*noiseAt(a*5.12+43.)+.09*noiseAt(a*13.49)-.5;
  float roll = clamp(.46+1.64*air+.14*sin(p.x*8.+uTime*.427+air*9.),0.,1.);
  float wake = bell((p.y-.768+.031*sin(15.*p.x-.43*uTime)+.027*air)*23.);
  float thin = (roll-.46)*bell((p.y-.737)*6.17);
  float bank = roll*wake-.46*bell((p.y-.768)*20.);
  float density = (.128*thin+.041*bank)*bell((p.x+.25)*3.17);
  return density*vec3(.86,.95,.97);
}

// Wind shears the falling lines. Each layer has its own depth, projected
// velocity and slight lateral drift. There is no per-drop CPU simulation.
float rainLayer(vec2 p, float z, float speed, float angle) {
  float scale = focal/z;
  vec2 q = p/scale+vec2(.60*uMouse.x,0.);
  q.x += angle*q.y+.049*sin(.61*uTime+z);
  q.y -= speed*uTime;
  vec2 cell = fract(q*.112+z*.19);
  return texture(uAtlas,(vec2(1024.5,1024.5)+cell*511.)/atlas).r;
}

void main() {
  vec2 uv = FlutterFragCoord().xy/uRes;
  float ratio = uRes.x/uRes.y;
  // On wide displays crop around the lobby, not the center of the sky.
  float field = min(1.,2./ratio);
  vec2 p = (uv-vec2(.5,.70))*vec2(ratio,1.)*field;
  p += vec2(min(.208*max(0.,2.-ratio),.23),.70);
  p += uMouse*vec2(.006,-.008);
  vec2 cam = vec2(uMouse.x*.712+sin(uTime*.084)*.174,-.35*uMouse.y);
  vec2 origin = localXZ(cam-vec2(16.96,56.));
  vec2 dir = localXZ(vec2(p.x/focal,1.));
  float slope = (p.y-.748)/focal;

  // Intersect the ray with the two vertical facades, the projecting upper
  // storeys, the curb and the ground. The skybridge is much further away.
  vec2 face = -origin/dir;
  vec2 upper = (-.86-origin)/dir;
  float wallZ = max(face.x,face.y);
  float galleryZ = max(upper.x,upper.y);
  float curbZ = (-14.6-origin.y)/dir.y;
  float lip = .748+focal*(eye-curb)/curbZ;
  float road = .748+focal*eye/curbZ;
  float pavement = smoothstep(road-.0007,road+.002,p.y);
  float z = mix(wallZ,galleryZ,smoothstep(6.8,7.3,eye-slope*wallZ));
  z = mix(z,158.,smoothstep(40.,54.,origin.x+dir.x*galleryZ));
  float apronZ = (eye-curb)/max(.0001,slope);
  z = min(z,max(curbZ,apronZ));
  z = mix(z,eye/max(.0001,slope),pavement);
  vec2 q = p+(cam*focal-p*cam.y)/(z+cam.y);
  float farSky = (1.-smoothstep(-.41,-.27,p.x))*(1.-smoothstep(.59,.756,p.y));
  q = mix(q,p+uMouse*vec2(.0013,.0009),farSky);
  vec2 samplePx = vec2(1024.,512.)+(q-vec2(0.,.5))*(1024./1.06);

  float sparkle = 0.;
  if (pavement>.0) {
    // Reconstruct the wet surface in world coordinates, not screen space.
    vec2 floorXZ = origin+dir*z+vec2(31.,42.);
    float wind = uTime*.335;
    float broad = noiseAt(floorXZ*vec2(1.08,2.11));
    float slow = noiseAt(floorXZ*vec2(1.63,5.72)+wind*vec2(1.,-.42));
    float fast = noiseAt(floorXZ*vec2(4.,13.25)+wind*vec2(-.82,1.44));
    float wave = (slow-.5)+.44*(fast-.5);
    float wet = pavement*smoothstep(.28,.76,broad);
    samplePx.y += wave*(.55+1.78*wet)*pavement;
    vec2 cell = floorXZ*vec2(6.,8.);
    float seed = noiseAt(floor(cell));
    float age = fract(.57*uTime+seed*11.);
    float radius = length(fract(cell)-.5);
    float ring = bell((radius-age*.96)*10.)*(1.-smoothstep(.015,.343,age));
    sparkle = wet*bell((p.x-.56)*1.65)*(.027*wave+.23*ring*smoothstep(.73,.98,seed));
  }

  vec3 col = texture(uAtlas,clamp(samplePx,vec2(.5),vec2(2047.5,1023.5))/atlas).rgb;
  // The shared optics pass adds bloom to the baked cove lighting.
  col -= .18*max(col-.72,0.);
  col += sparkle*vec3(.83,.94,1.);
  if (samplePx.y<512. && samplePx.x>720. && samplePx.x<1744.) {
    col += passingLight(samplePx,origin+dir*galleryZ+.86,eye-slope*galleryZ);
  }
  if (p.y>.37) {
    col += mist(p)*(1.-smoothstep(lip-.012,road+.018,p.y));
  }
  vec2 led = vec2(q.x+.637,q.y-.474-.047*q.x);
  float flash = bell((fract(uTime*.23)-.43)*4.66);
  col += vec3(1.,.156,.047)*flash*(.36*bell(length(led)*451.)+.084*bell(length(led)*89.));

  vec2 lamp = (p-vec2(.28,.689))*vec2(1.87,4.38);
  float lit = exp(-dot(lamp,lamp));
  float drops = .83*rainLayer(p,32.2,4.23,.164)+
                .92*rainLayer(p,19.3,5.16,.172)+
                rainLayer(p,10.1,5.93,.151);
  col += vec3(.87,.959,1.)*drops*(.011+.045*lit);
  fragColor = vec4(max(col,vec3(0.)),1.);
}
