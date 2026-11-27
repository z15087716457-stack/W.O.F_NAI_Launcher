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
  float v=0.0, a=0.5;
  for(int i=0;i<4;i++){ v+=a*noise(p); p=p*2.03+vec2(5.1,-2.7); a*=0.5; }
  return v;
}

vec3 lanternLayer(vec2 p, float scale, float speed, float t, float flow, float wind, float seed, float glowScale){
  vec2 uv = p * scale;
  uv.x -= wind * (1.2 / scale) * (p.y + 0.7);
  uv.y -= flow * speed;
  vec2 id = floor(uv);
  vec2 f  = fract(uv) - 0.5;

  vec3 acc = vec3(0.0);
  for(int dy=-1; dy<=1; dy++){
    for(int dx=-1; dx<=1; dx++){
      vec2 cid = id + vec2(float(dx), float(dy));
      float r = hash(cid + seed);
      if(r < 0.62) continue;
      vec2 off = vec2(hash(cid + seed + 3.1) - 0.5, hash(cid + seed + 7.9) - 0.5) * 0.68;
      off.x += sin(t * (1.1 + r * 0.9) + r * 20.0) * 0.10;
      vec2 d = f - vec2(float(dx), float(dy)) - off;

      float sz = mix(0.11, 0.20, fract(r * 13.7));
      float wAtY = sz * (0.72 + 0.22 * clamp(d.y / sz, -1.0, 1.0));
      float body = smoothstep(wAtY + 0.035, wAtY - 0.025, abs(d.x)) * smoothstep(sz * 1.25 + 0.035, sz * 1.25 - 0.025, abs(d.y));
      float flame = exp(-length((d - vec2(0.0, -sz * 0.45)) / sz) * 2.4);
      float halo  = exp(-length(d) * (4.2 / glowScale)) * 0.42;
      float flick = 0.88 + 0.12 * sin(t * 9.0 + r * 50.0);

      vec3 paperC = mix(vec3(1.00, 0.42, 0.14), vec3(1.00, 0.88, 0.48), clamp(flame * 1.35, 0.0, 1.0));
      acc += paperC * body * 1.22 * flick;
      acc += vec3(1.00, 0.98, 0.80) * exp(-length((d - vec2(0.0, -sz * 0.55)) / sz) * 5.0) * body * 1.05;
      acc += vec3(1.00, 0.54, 0.18) * halo * flick;
    }
  }
  return acc;
}

vec3 orientalPagoda(vec2 p, vec2 base, float baseW, float tierH, int tiers, float t){
  vec2 q = p - base;
  float solid = 0.0;
  float winLight = 0.0;
  float eaveLantern = 0.0;

  for(int i=0; i<3; i++){
    if(i >= tiers) break;
    float fi = float(i);
    float shrink = pow(0.78, fi);
    float wWall = baseW * shrink * 0.62;
    float wEave = baseW * shrink * 1.18;
    float y0 = fi * tierH;
    float yRoof = y0 + tierH * 0.68;
    float yTop  = y0 + tierH * 1.16;

    float wall = smoothstep(wWall + 0.005, wWall - 0.005, abs(q.x)) * step(y0 - 0.02, q.y) * step(q.y, yRoof + 0.01);
    solid = max(solid, wall);

    float ax = abs(q.x);
    float u = clamp(ax / wEave, 0.0, 1.0);
    float slopeTop = mix(yTop, yRoof + 0.015, pow(u, 0.68)) + pow(max(0.0, u - 0.62) / 0.38, 2.0) * 0.052 * shrink;
    float slopeBot = yRoof - 0.018 + pow(max(0.0, u - 0.58) / 0.42, 2.0) * 0.044 * shrink;
    float roof = smoothstep(wEave + 0.006, wEave - 0.006, ax) * smoothstep(slopeTop + 0.006, slopeTop - 0.006, q.y) * smoothstep(slopeBot - 0.006, slopeBot + 0.006, q.y);
    solid = max(solid, roof);

    float winBand = step(y0 + tierH * 0.18, q.y) * step(q.y, yRoof - tierH * 0.14) * step(ax, wWall * 0.72);
    float winCol = smoothstep(0.18, 0.32, abs(sin((q.x / max(0.04, wWall)) * 7.5)));
    winLight = max(winLight, winBand * (1.0 - winCol) * 0.92);

    float sway = sin(t * 2.2 + fi * 1.7) * 0.006;
    vec2 lPos = vec2(wEave * 0.92 + sway, slopeBot - 0.022);
    float dLan = length((vec2(ax, q.y) - lPos) * vec2(1.15, 0.85));
    eaveLantern += exp(-dLan * 58.0) * 1.35 + exp(-dLan * 16.0) * 0.28;
  }

  float topY = float(tiers) * tierH;
  float spire = smoothstep(0.010, 0.003, abs(q.x)) * step(topY - 0.04, q.y) * step(q.y, topY + 0.13);
  float pearl = smoothstep(0.018, 0.008, length(q - vec2(0.0, topY + 0.04)));
  solid = max(solid, max(spire, pearl));

  float plinth = smoothstep(baseW * 0.95, baseW * 0.90, abs(q.x)) * step(q.y, 0.02);
  solid = max(solid, plinth);

  return vec3(solid, winLight * solid, eaveLantern);
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  float wind = uMouse.x * 1.15 + sin(t * 0.35) * 0.22;
  vec2 vp = p + vec2(uMouse.x * 0.045, -uMouse.y * 0.035 - uScroll * 0.03);

  vec3 skyTop = vec3(0.020, 0.038, 0.095);
  vec3 skyMid = vec3(0.055, 0.100, 0.200);
  vec3 skyVal = vec3(0.24, 0.15, 0.15);
  vec3 col = mix(skyVal, skyMid, smoothstep(-0.46, 0.02, vp.y));
  col = mix(col, skyTop, smoothstep(-0.02, 0.52, vp.y));

  float clouds = fbm(vec2(vp.x * 1.8 + t * 0.025, vp.y * 3.0));
  col += vec3(0.08, 0.12, 0.22) * clouds * 0.52;
  float valleyGlow = exp(-pow((vp.y + 0.38) * 2.8, 2.0)) * exp(-vp.x * vp.x * 1.3);
  col += vec3(0.95, 0.48, 0.16) * valleyGlow * (0.44 + uEnergy * 0.30);

  vec2 sId = floor(vp * 42.0);
  if(hash(sId) > 0.965 && vp.y > 0.08){
    float tw = 0.4 + 0.6 * sin(t * 2.5 + hash(sId) * 40.0);
    col += vec3(0.75, 0.88, 1.00) * smoothstep(0.22, 0.0, length(fract(vp * 42.0) - 0.5)) * tw * smoothstep(0.08, 0.35, vp.y);
  }

  float mtnFar = -0.14 + 0.08 * sin(vp.x * 2.1 + 1.1) + 0.045 * fbm(vec2(vp.x * 3.5, 1.0));
  col = mix(col, vec3(0.032, 0.052, 0.100), smoothstep(mtnFar + 0.010, mtnFar - 0.010, vp.y) * 0.82);
  float mtnNear = -0.24 + 0.06 * sin(vp.x * 3.6 - 0.7) + 0.035 * fbm(vec2(vp.x * 5.2, 4.0));
  col = mix(col, vec3(0.020, 0.032, 0.065), smoothstep(mtnNear + 0.008, mtnNear - 0.008, vp.y) * 0.92);

  col += lanternLayer(vp, 15.0, 0.20, t, uFlow, wind, 1.7, 0.55) * 0.48;
  col += lanternLayer(vp,  9.5, 0.32, t, uFlow, wind, 9.3, 0.78) * 0.78;
  col += lanternLayer(vp,  5.6, 0.44, t, uFlow, wind, 23.4, 1.00) * 1.00;
  // 3 槽位平滑放飞的独立升灯群（连点连续升腾，绝不闪烁跳跃！）
  if(uW0.w > 0.01) col += lanternLayer(vp - vec2(uW0.x * 0.26, -0.50 + uW0.z * 1.25), 4.6, 0.16, t, t, wind * 0.45, 41.2, 1.05) * uW0.w * 0.92;
  if(uW1.w > 0.01) col += lanternLayer(vp - vec2(uW1.x * 0.26, -0.50 + uW1.z * 1.25), 4.8, 0.16, t, t, wind * 0.45, 57.6, 1.05) * uW1.w * 0.92;
  if(uW2.w > 0.01) col += lanternLayer(vp - vec2(uW2.x * 0.26, -0.50 + uW2.z * 1.25), 4.5, 0.16, t, t, wind * 0.45, 73.1, 1.05) * uW2.w * 0.92;

  float waterLine = -0.34;
  if(vp.y < waterLine){
    float dy = waterLine - vp.y;
    float wob = sin(dy * 95.0 - t * 3.2) * 0.018 + sin(vp.x * 24.0 + t * 1.5) * 0.005;
    float riverRef = exp(-abs(vp.x + wob) * 2.0) * exp(-dy * 4.5);
    float sparkles = pow(noise(vec2(vp.x * 26.0, dy * 65.0 - t * 2.5)), 4.0) * exp(-abs(vp.x) * 1.5);
    vec3 riverC = vec3(0.018, 0.036, 0.082) + vec3(1.00, 0.56, 0.20) * (riverRef * 0.78 + sparkles * 0.65);
    col = mix(col, riverC, smoothstep(waterLine, waterLine - 0.025, vp.y));
  }

  vec3 pagL = orientalPagoda(vp, vec2(-0.62, -0.35), 0.28, 0.185, 3, t);
  vec3 pagR = orientalPagoda(vp, vec2( 0.66, -0.36), 0.27, 0.165, 2, t + 1.4);
  float bridgeY = -0.335 + 0.042 * exp(-vp.x * vp.x * 16.0);
  float bridgeArch = smoothstep(0.036, 0.028, length(vec2(vp.x * 1.0, (vp.y + 0.35) * 1.6)));
  float bridge = step(abs(vp.x), 0.42) * smoothstep(bridgeY + 0.006, bridgeY - 0.006, vp.y) * step(-0.365, vp.y) * (1.0 - bridgeArch);

  float archSolid = clamp(max(max(pagL.x, pagR.x), bridge), 0.0, 1.0);
  float winGlow   = clamp(pagL.y + pagR.y, 0.0, 1.0);
  float lanGlow   = pagL.z + pagR.z;

  vec3 archCol = vec3(0.020, 0.028, 0.052) + vec3(0.14, 0.08, 0.05) * valleyGlow;
  archCol = mix(archCol, vec3(1.00, 0.68, 0.26) * 1.15, winGlow);
  col = mix(col, archCol, archSolid);
  col += vec3(1.00, 0.36, 0.16) * lanGlow * 0.75;

  vec2 rainUv = vec2(vp.x * 24.0 + vp.y * 5.0 - wind * 2.0, vp.y * 4.5 + t * 7.5);
  float rain = pow(noise(rainUv), 6.0) * 0.25;
  col += vec3(0.70, 0.82, 0.98) * rain * (0.35 + valleyGlow * 1.3);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
