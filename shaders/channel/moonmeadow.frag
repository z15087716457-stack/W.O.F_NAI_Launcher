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
  for(int i=0;i<5;i++){ v+=a*noise(p); p=m*p*2.02+vec2(4.9,-3.3); a*=0.5; }
  return v;
}

float sdSegment(vec2 p, vec2 a, vec2 b){
  vec2 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
  return length(pa - ba * h);
}

float hillH(vec2 xz){
  return sin(xz.x * 0.22 + 0.5) * 0.50 + cos(xz.y * 0.18 - 0.3) * 0.40 + (fbm(xz * 0.14) - 0.5) * 0.98;
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  vec3 ro = vec3(uMouse.x * 0.62, 1.65 - uMouse.y * 0.20, uFlow * 0.46 - uScroll * 1.5);
  vec3 rd = normalize(vec3(p.x, p.y - 0.03, 1.24));
  float yaw = uMouse.x * 0.16;
  float pitch = -uMouse.y * 0.11;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  // ── 梦核苍穹 + 违背比例的纹理巨月 ──
  vec3 skyTop = vec3(0.020, 0.048, 0.125);
  vec3 skyHor = vec3(0.145, 0.29, 0.43);
  vec3 col = mix(skyHor, skyTop, smoothstep(-0.07, 0.56, rd.y));

  vec2 moonPos = vec2(0.08, 0.175);
  vec2 mp = vec2(rd.x, rd.y) - moonPos;
  float mr = length(mp);
  float moonR = 0.280;
  col += vec3(0.28, 0.52, 0.72) * exp(-mr * 3.0) * 0.46;
  col += vec3(0.55, 0.78, 0.92) * exp(-max(0.0, mr - moonR) * 18.0) * 0.34;

  if(mr < moonR){
    float nz = sqrt(max(0.0, 1.0 - (mr / moonR) * (mr / moonR)));
    vec2 mUV = mp / moonR;
    float maria1 = fbm(mUV * 2.8 + vec2(1.2, -0.6));
    float maria2 = fbm(mUV * 6.5 - vec2(2.1, 1.4));
    float crater = smoothstep(0.58, 0.72, noise(mUV * 12.0));
    float darkSea = smoothstep(0.40, 0.64, maria1) * 0.75 + smoothstep(0.48, 0.74, maria2) * 0.25;
    vec3 moonDark   = vec3(0.36, 0.48, 0.62);
    vec3 moonMid    = vec3(0.68, 0.76, 0.82);
    vec3 moonBright = vec3(0.88, 0.90, 0.86);
    vec3 mCol = mix(moonBright, moonDark, clamp(darkSea, 0.0, 0.88));
    mCol = mix(mCol, moonMid, crater * 0.22);
    float shade = 0.66 + 0.34 * nz + 0.10 * mUV.x;
    mCol *= clamp(shade, 0.52, 0.96);
    col = mix(col, mCol, smoothstep(moonR, moonR - 0.008, mr));
  }

  if(rd.y > -0.04){
    vec2 cUv = vec2(rd.x * 2.1 + t * 0.016, rd.y * 5.0);
    float cl = smoothstep(0.48, 0.78, fbm(cUv)) * smoothstep(-0.02, 0.14, rd.y) * smoothstep(0.55, 0.14, rd.y);
    vec3 clCol = mix(vec3(0.08, 0.15, 0.26), vec3(0.62, 0.78, 0.88), exp(-mr * 2.4));
    col = mix(col, clCol, cl * 0.50);
  }

  vec2 stUv = vec2(rd.x, rd.y) * 58.0;
  if(mr > moonR + 0.03 && rd.y > 0.04 && hash(floor(stUv)) > 0.965){
    float tw = 0.45 + 0.55 * sin(t * 2.2 + hash(floor(stUv)) * 40.0);
    col += vec3(0.84, 0.94, 1.00) * smoothstep(0.22, 0.0, length(fract(stUv) - 0.5)) * tw;
  }

  // ── 柔和月雾远山脊（与草海地平线同色调，彻底消除右侧生硬黑缝！）+ 风中优雅舒展的孤独大树 ──
  float hillMound = 0.056 * exp(-pow((rd.x + 0.19) * 2.8, 2.0));
  float ridgeY = -0.058 + hillMound + 0.014 * sin(rd.x * 2.8 + 0.4);
  float ridgeMask = smoothstep(ridgeY + 0.008, ridgeY - 0.008, rd.y);

  // 远山在孤树山丘处略深，向右逐渐融入银青月雾地平线（绝不出现黑边断层！）
  vec3 fogHorizon = vec3(0.165, 0.34, 0.47);
  float leftDepth = exp(-pow((rd.x + 0.19) * 2.1, 2.0));
  vec3 ridgeBase = mix(fogHorizon * 0.76, vec3(0.045, 0.125, 0.185), leftDepth * 0.82);
  float ridgeRim = smoothstep(ridgeY - 0.026, ridgeY, rd.y) * exp(-abs(rd.x - 0.05) * 1.4);
  vec3 ridgeCol = mix(ridgeBase, vec3(0.38, 0.64, 0.76), ridgeRim * 0.45);
  col = mix(col, ridgeCol, ridgeMask);

  // 牢牢扎根于左丘巅峰的顺风舒展大树（修长微倾枝干 + 7 簇错落风吹叶冠 + 透光缝隙 + 月光银边！）
  float treeX = -0.185;
  float treeGroundY = -0.058 + 0.056 * exp(-pow((treeX + 0.19) * 2.8, 2.0)) + 0.014 * sin(treeX * 2.8 + 0.4);
  vec2 trP = vec2(rd.x - treeX, rd.y - treeGroundY);
  float windBend = sin(t * 1.35) * 0.0045 + uEnergy * 0.0055;

  float dTrunk = sdSegment(trP, vec2(-0.004, -0.040), vec2(0.014 + windBend * 0.4, 0.088)) - mix(0.011, 0.0048, clamp((trP.y + 0.02) / 0.11, 0.0, 1.0));
  float dBrL   = sdSegment(trP, vec2(0.007, 0.062), vec2(-0.034 + windBend, 0.112)) - 0.0038;
  float dBrR1  = sdSegment(trP, vec2(0.011, 0.072), vec2( 0.064 + windBend * 1.2, 0.126)) - 0.0038;
  float dBrR2  = sdSegment(trP, vec2(0.010, 0.084), vec2( 0.022 + windBend * 1.1, 0.140)) - 0.0034;
  float trunkMask = smoothstep(0.0035, -0.0018, min(min(dTrunk, dBrL), min(dBrR1, dBrR2)));

  float lf = (fbm(trP * 44.0 + vec2(-t * 0.55 - uEnergy * 0.4, 0.0)) - 0.5) * 0.022;
  float c1 = length((trP - vec2(-0.036 + windBend,       0.118)) * vec2(0.85, 1.35)) - 0.038 + lf;
  float c2 = length((trP - vec2( 0.005 + windBend * 1.1, 0.146)) * vec2(0.80, 1.25)) - 0.044 + lf;
  float c3 = length((trP - vec2( 0.052 + windBend * 1.4, 0.140)) * vec2(0.72, 1.40)) - 0.042 + lf;
  float c4 = length((trP - vec2( 0.088 + windBend * 1.7, 0.124)) * vec2(0.68, 1.55)) - 0.032 + lf; // 随风向右拖曳的梢尾叶簇！
  float c5 = length((trP - vec2( 0.022 + windBend * 0.9, 0.108)) * vec2(0.78, 1.40)) - 0.030 + lf;
  float canopyD = min(min(min(c1, c2), min(c3, c4)), c5);
  // 边缘微透月光缝隙，告别呆板黑蘑菇！
  float lace = smoothstep(0.66, 0.78, noise(trP * 85.0 + vec2(-t * 0.5, 0.0))) * smoothstep(-0.016, 0.0, canopyD);
  float canopyMask = smoothstep(0.005, -0.003, canopyD) * (1.0 - lace * 0.75);
  float rimLight = smoothstep(0.011, -0.002, canopyD) * smoothstep(-0.016, 0.004, canopyD) * smoothstep(-0.02, 0.06, trP.x);

  float treeSil = clamp(trunkMask + canopyMask, 0.0, 1.0);
  col = mix(col, vec3(0.018, 0.046, 0.082), treeSil * 0.95);
  col += vec3(0.58, 0.86, 0.94) * rimLight * 0.56;

  // ── 3D 光线步进起伏无尽草海 + 细腻顺风草纹 + 3 槽位叠加月光风涌！──
  float dist = 0.0;
  bool hit = false;
  vec3 pos = ro;
  for(int i=0; i<72; i++){
    pos = ro + rd * dist;
    float h = hillH(pos.xz) - 0.35;
    float d = pos.y - h;
    if(d < 0.02){ hit = true; break; }
    dist += clamp(d * 0.55, 0.08, 0.95);
    if(dist > 44.0) break;
  }

  if(hit){
    float windCoord = pos.z * 0.44 - pos.x * 0.25 - uFlow * 1.25 + fbm(pos.xz * 0.38) * 2.1;
    float windWave = pow(0.5 + 0.5 * sin(windCoord), 2.5);
    // 3 槽位独立平滑扩散的月光风浪（连点叠出层层银浪！）
    float pulseWave =
      exp(-abs(dist - uW0.z * 38.0) * 0.30) * uW0.w +
      exp(-abs(dist - uW1.z * 38.0) * 0.30) * uW1.w +
      exp(-abs(dist - uW2.z * 38.0) * 0.30) * uW2.w;
    pulseWave = clamp(pulseWave, 0.0, 1.25);

    // 顺风梳理的细腻草丛条纹质感
    float blades = 0.58 + 0.42 * noise(vec2(pos.x * 11.0 - pos.z * 3.8 + t * 1.1, pos.z * 3.2 - t * 0.6));
    float moonPath = exp(-pow((pos.x - 1.2) * 0.14, 2.0));

    vec3 darkGrass  = vec3(0.018, 0.095, 0.140);
    vec3 midGrass   = vec3(0.055, 0.235, 0.275);
    vec3 silverTip  = vec3(0.68, 0.93, 0.96);

    float waveMix = clamp(windWave * 0.78 + pulseWave * 0.95, 0.0, 1.0);
    vec3 grassCol = mix(darkGrass, midGrass, blades);
    grassCol = mix(grassCol, silverTip, waveMix * (0.42 + 0.52 * moonPath) * (0.72 + 0.28 * blades));

    // 远处柔滑融入与远山完全一致的月雾地平线（零接缝！）
    float fog = 1.0 - exp(-dist * 0.048);
    col = mix(grassCol, fogHorizon, smoothstep(0.0, 1.0, fog));
  }

  // ── 漫天慢闪漂浮的暖金与青白萤火虫（连点只温柔增多上浮，绝不闪烁抽搐！）──
  for(int l=0; l<2; l++){
    float sc = l == 0 ? 8.5 : 14.5;
    vec2 fUv = p * sc + vec2(sin(t * 0.55 + float(l)*2.0 + p.y * 3.0) * 0.45 - uMouse.x * 0.55 - uFlow * 0.18, -uFlow * 0.32);
    vec2 fid = floor(fUv), ff = fract(fUv) - 0.5;
    float r = hash(fid + float(l)*17.3);
    if(r > 0.88 && p.y < 0.30){
      vec2 off = (vec2(hash(fid+2.3), hash(fid+8.9)) - 0.5) * 0.5;
      float blink = pow(0.5 + 0.5 * sin(t * (2.2 + r * 2.5) + r * 40.0), 2.0);
      float ffGlow = exp(-length(ff - off) * 15.0) * blink;
      vec3 fCol = r > 0.93 ? vec3(0.65, 1.00, 0.88) : vec3(1.00, 0.92, 0.52);
      col += fCol * ffGlow * (0.88 + uEnergy * 0.65);
    }
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
