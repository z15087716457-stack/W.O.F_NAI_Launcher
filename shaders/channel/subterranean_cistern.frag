#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform float uFlow;
uniform vec2 uMouse;
uniform float uScroll;
uniform vec4 uW0;
uniform vec4 uW1;
uniform vec4 uW2;
uniform float uEnergy;
out vec4 fragColor;

float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453123); }
float noise(vec2 p){
  vec2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
  return mix(mix(hash(i),hash(i+vec2(1,0)),f.x), mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x), f.y);
}
float fbm(vec2 p){
  float v=0.0, a=0.5; mat2 m=mat2(0.8,0.6,-0.6,0.8);
  for(int i=0;i<4;i++){ v+=a*noise(p); p=m*p*2.02+vec2(3.3,-4.1); a*=0.5; }
  return v;
}
float sdBox(vec3 p, vec3 b){ vec3 q=abs(p)-b; return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0); }
vec2 opU(vec2 a, vec2 b){ return a.x < b.x ? a : b; }

// 材质ID: 1=巨型清水混凝土方柱与井字梁穹顶, 2=顶部冷白通风天井灯槽
vec2 mapCistern(vec3 p){
  float per = 5.6;
  float qx = mod(p.x, per) - per * 0.5;
  float qz = mod(p.z, per) - per * 0.5;

  float colMain = sdBox(vec3(qx, p.y - 1.5, qz), vec3(0.76, 3.3, 0.76)) - 0.04;
  float colCap  = sdBox(vec3(qx, p.y - 4.05, qz), vec3(1.02, 0.35, 1.02));
  float colBase = sdBox(vec3(qx, p.y + 1.32, qz), vec3(0.88, 0.24, 0.88));
  float pillar  = min(colMain, min(colCap, colBase));

  float beamX = sdBox(vec3(0.0, p.y - 4.32, qz), vec3(99.0, 0.42, 0.52));
  float beamZ = sdBox(vec3(qx, p.y - 4.32, 0.0), vec3(0.52, 0.42, 99.0));
  float ceilSlab = 4.68 - p.y;
  float structure = min(pillar, min(ceilSlab, min(beamX, beamZ)));
  vec2 res = vec2(structure, 1.0);

  float lzPer = per * 2.0;
  float lqz = mod(p.z + per * 0.5, lzPer) - lzPer * 0.5;
  float lqx = mod(p.x + per * 0.5, per) - per * 0.5;
  float ventLight = sdBox(vec3(lqx, p.y - 4.65, lqz), vec3(0.85, 0.08, 1.05));
  res = opU(res, vec2(ventLight, 2.0));

  return res;
}

vec3 calcNorm(vec3 p){
  vec3 acc = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 k = (i == 0) ? vec3( 1.0, -1.0, -1.0) :
             (i == 1) ? vec3(-1.0, -1.0,  1.0) :
             (i == 2) ? vec3(-1.0,  1.0, -1.0) :
                        vec3( 1.0,  1.0,  1.0);
    acc += k * mapCistern(p + k * 0.012).x;
  }
  return normalize(acc);
}

vec3 shadeCistern(vec3 pos, vec3 n, float matId, float dist, float ao, float scanWave){
  if(matId > 1.5) return vec3(0.86, 0.96, 1.00) * 1.45;

  float per = 5.6;
  float lzPer = per * 2.0;
  float lqz = mod(pos.z + per * 0.5, lzPer) - lzPer * 0.5;
  float lqx = mod(pos.x + per * 0.5, per) - per * 0.5;
  vec3 toVent = vec3(-lqx, 4.55 - pos.y, -lqz);
  float dVent = length(toVent);
  float ventDiff = max(dot(n, normalize(toVent)), 0.0);
  float ventAtt = exp(-dVent * 0.24) * (0.45 + 0.55 * ventDiff);

  float liftSeam = smoothstep(0.032, 0.0, abs(fract((pos.y + 1.45) * 0.85) - 0.5));
  float waterStain = smoothstep(-0.15, -1.35, pos.y);
  float tex = 0.84 + 0.16 * fbm(vec2(pos.x * 1.1 + pos.z * 1.1, pos.y * 1.4));
  vec3 conc = vec3(0.44, 0.47, 0.49) * tex * (1.0 - liftSeam * 0.22);
  conc = mix(conc, vec3(0.16, 0.20, 0.22), waterStain * 0.65);

  vec3 amb = vec3(0.09, 0.14, 0.17) * ao;
  vec3 key = vec3(0.72, 0.90, 0.96) * ventAtt * 1.45 * ao;
  vec3 bounce = vec3(0.14, 0.26, 0.30) * max(0.0, -n.y) * ventAtt * 0.65;
  vec3 pulseC = vec3(0.45, 0.92, 0.98) * scanWave * 0.42;

  vec3 c = conc * (amb + key + bounce) + pulseC;
  vec3 fogCol = vec3(0.045, 0.075, 0.092);
  return mix(c, fogCol, 1.0 - exp(-dist * 0.046));
}

void addCisternRipple(vec2 wpXZ, vec2 roXZ, vec4 wave, inout vec2 grad, inout float shim){
  if(wave.w < 0.001) return;
  vec2 c = vec2(roXZ.x + wave.x * 3.0, roXZ.y + 6.5 - wave.y * 2.8);
  vec2 delta = wpXZ - c;
  float d = length(delta);
  float r = 0.20 + wave.z * 14.0;
  float w = sin((d - r) * 6.5) * exp(-abs(d - r) * 1.05) * wave.w * 0.075;
  grad += normalize(delta + vec2(1e-4)) * w;
  shim += abs(w);
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  float camZ = uFlow * 0.52 - uScroll * 1.6;
  vec3 ro = vec3(uMouse.x * 0.65, 0.15 - uMouse.y * 0.24, camZ);
  vec3 rd = normalize(vec3(p.x, p.y + 0.04, 1.16));
  float yaw = uMouse.x * 0.22;
  float pitch = -uMouse.y * 0.15;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  vec3 fogCol = vec3(0.045, 0.075, 0.092);
  vec3 col = fogCol;
  float waterY = -1.42;

  float dist = 0.0;
  vec2 hit = vec2(0.0);
  bool hitSolid = false;
  bool hitWater = false;
  vec3 pos = ro;
  float shaftGlow = 0.0;

  for(int i=0; i<90; i++){
    pos = ro + rd * dist;
    if(rd.y < -0.001 && pos.y <= waterY){
      float tw = (waterY - ro.y) / rd.y;
      if(tw > 0.05 && tw <= dist + 0.4){
        dist = tw;
        pos = ro + rd * dist;
        hitWater = true;
        break;
      }
    }
    hit = mapCistern(pos);
    if(dist > 1.2 && dist < 34.0 && pos.y > waterY){
      float lqz = mod(pos.z + 2.8, 11.2) - 5.6;
      float lqx = mod(pos.x + 2.8, 5.6) - 2.8;
      float coneR = 0.95 + max(0.0, 4.6 - pos.y) * 0.24;
      float inCone = smoothstep(coneR, coneR * 0.15, length(vec2(lqx, lqz)));
      shaftGlow += inCone * exp(-dist * 0.055) * 0.015 * min(hit.x, 0.75);
    }
    if(hit.x < 0.010){ hitSolid = true; break; }
    dist += clamp(hit.x * 0.82, 0.03, 0.85);
    if(dist > 46.0) break;
  }

  float scanWave =
    exp(-abs(dist - uW0.z * 38.0) * 0.34) * uW0.w +
    exp(-abs(dist - uW1.z * 38.0) * 0.34) * uW1.w +
    exp(-abs(dist - uW2.z * 38.0) * 0.34) * uW2.w;
  scanWave = clamp(scanWave, 0.0, 1.25);

  if(hitSolid){
    vec3 n = calcNorm(pos);
    float ao = clamp((mapCistern(pos + n * 0.42).x / 0.42) * 0.68 + 0.32, 0.18, 1.0);
    col = shadeCistern(pos, n, hit.y, dist, ao, scanWave);
  } else if(hitWater){
    vec2 ripGrad = vec2(0.0);
    float ripShim = 0.0;
    addCisternRipple(pos.xz, ro.xz, uW0, ripGrad, ripShim);
    addCisternRipple(pos.xz, ro.xz, uW1, ripGrad, ripShim);
    addCisternRipple(pos.xz, ro.xz, uW2, ripGrad, ripShim);

    float micro = sin(pos.x * 4.5 + t * 0.8) * cos(pos.z * 4.2 - t * 0.65) * 0.005;
    vec3 wn = normalize(vec3(micro + ripGrad.x, 1.0, micro + ripGrad.y));
    vec3 rRd = reflect(rd, wn);
    vec3 rRo = pos + vec3(0.0, 0.03, 0.0);

    float rDist = 0.0;
    vec2 rHit = vec2(0.0);
    bool rOk = false;
    vec3 rPos = rRo;
    for(int j=0; j<46; j++){
      rPos = rRo + rRd * rDist;
      rHit = mapCistern(rPos);
      if(rHit.x < 0.025){ rOk = true; break; }
      rDist += clamp(rHit.x * 0.90, 0.06, 1.25);
      if(rDist > 34.0) break;
    }

    vec3 reflCol = fogCol;
    if(rOk){
      vec3 rn = calcNorm(rPos);
      reflCol = shadeCistern(rPos, rn, rHit.y, dist + rDist, 0.72, scanWave * 0.6);
    }

    float fres = 0.24 + 0.68 * pow(1.0 - max(dot(-rd, wn), 0.0), 3.0);
    vec3 darkFloor = vec3(0.022, 0.042, 0.052);
    col = mix(darkFloor, reflCol, fres);
    col += vec3(0.68, 0.94, 1.00) * min(ripShim, 0.22) * 3.0;
    col = mix(col, fogCol, 1.0 - exp(-dist * 0.046));
  }

  col += vec3(0.55, 0.84, 0.92) * clamp(shaftGlow, 0.0, 0.45);
  float _uKeep = (uEnergy) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
}
