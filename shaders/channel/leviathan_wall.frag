#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform float uScroll;
uniform float uPulse;
uniform vec2 uPulsePos;
out vec4 fragColor;

float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453123); }
float noise(vec2 p){
  vec2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
  return mix(mix(hash(i),hash(i+vec2(1,0)),f.x), mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x), f.y);
}
float fbm(vec2 p){
  float v=0.0, a=0.5; mat2 m=mat2(0.8,0.6,-0.6,0.8);
  for(int i=0;i<4;i++){ v+=a*noise(p); p=m*p*2.02+vec2(3.7,-5.1); a*=0.5; }
  return v;
}
float sdBox(vec3 p, vec3 b){ vec3 q=abs(p)-b; return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0); }
float sdCapsule(vec3 p, vec3 a, vec3 b, float r){
  vec3 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
  return length(pa - ba * h) - r;
}
float smin(float a, float b, float k){
  float h = clamp(0.5 + 0.5*(b - a)/k, 0.0, 1.0);
  return mix(b, a, h) - k*h*(1.0 - h);
}
vec2 opU(vec2 a, vec2 b){ return a.x < b.x ? a : b; }

// 材质ID: 1=前景渺小深海断崖与废弃钢构观测塔/悬垂锚链, 2=无边浓雾中永不见全貌的百米级海底活体巨山！
vec2 mapDeepA(vec3 p, float t){
  // 1) 前景渺小深海断崖 + 10 米锈蚀钢构观测塔 + 垂入黑渊的深海缆绳（强烈尺度锚点）
  float cliffDrop = smoothstep(-2.4, 0.4, p.x) * 8.5 + smoothstep(6.0, 11.0, p.z) * 7.5;
  float cliff = p.y + 1.55 + cliffDrop - fbm(p.xz * 0.45) * 0.85;

  vec3 tp = p - vec3(-3.15, -1.25, 7.2);
  float leg1 = sdCapsule(tp, vec3(-0.35, -0.5, -0.30), vec3(-0.14, 1.35, -0.12), 0.04);
  float leg2 = sdCapsule(tp, vec3( 0.35, -0.5, -0.30), vec3( 0.14, 1.35, -0.12), 0.04);
  float leg3 = sdCapsule(tp, vec3( 0.00, -0.5,  0.35), vec3( 0.00, 1.35,  0.14), 0.04);
  float plat = sdBox(tp - vec3(0.0, 1.36, 0.0), vec3(0.32, 0.06, 0.32));
  float antenna = sdCapsule(tp, vec3(0.0, 1.40, 0.0), vec3(0.0, 2.25, 0.0), 0.025);
  float cable1 = sdCapsule(p, vec3(-2.85, 0.05, 7.2), vec3(-0.85, -4.5, 9.8), 0.025);
  float cable2 = sdCapsule(p, vec3( 3.20, 3.20, 8.6), vec3( 2.85, -4.8, 9.2), 0.022);
  float foreRig = min(min(cliff, min(min(leg1, leg2), min(leg3, min(plat, antenna)))), min(cable1, cable2));
  vec2 res = vec2(foreRig, 1.0);

  // 2) 隐于深海浓雾更深处（z=34m）、庞大到彻底溢出四面屏幕的无尽巨躯（冰川速度 0.12 m/s 漂移！）
  //    左右两端与上下边界全部没入无边浓雾，观众永远只能窥见沧海一粟！
  float glacialX = mod(t * 0.12 + 48.0, 96.0) - 48.0;
  vec3 lp = p - vec3(glacialX, 2.8, 32.0);
  float slowWave = sin(lp.x * 0.055 - t * 0.18) * 1.9;
  vec3 q = vec3(lp.x, lp.y - slowWave, lp.z - cos(lp.x * 0.048 - t * 0.16) * 3.0);

  // 极其宏大、看不到首尾与顶端的深渊巨躯（下腹弧线压迫性悬在断崖观测塔上方，上方与两侧彻底没入浓雾！）
  float bodyWave = sin(q.x * 0.075) * 2.1;
  float plates = fbm(vec2(q.x * 0.18, q.y * 0.28)) * 1.65;
  float body = length(vec2((q.y - 3.0 - bodyWave) * 0.78, q.z * 0.82)) - (10.6 + plates);
  // 身下深处缓慢垂掠过海沟黑雾的巨型未知触帘与巨鳍边缘
  float tx = mod(q.x + 4.5, 9.0) - 4.5;
  float tid = floor((q.x + 4.5) / 9.0);
  float swayT = sin(q.y * 0.18 - t * 0.38 + tid * 2.1) * 1.25;
  float tendril = length(vec2(tx - swayT, q.z + 2.5)) - mix(0.95, 0.22, clamp((-q.y - 4.0) / 16.0, 0.0, 1.0));
  tendril = max(tendril, q.y + 3.8);

  float flap = sin(t * 0.24) * 1.6;
  float megaFin = sdCapsule(q, vec3(6.0, -2.8, -3.2), vec3(-5.5, -12.5 + flap, -8.5), 2.1);

  float titan = smin(body, megaFin, 2.4);
  titan = smin(titan, tendril, 1.2);
  res = opU(res, vec2(titan, 2.0));
  return res;
}

vec3 calcNorm(vec3 p, float t){
  vec3 acc = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 k = (i == 0) ? vec3( 1.0, -1.0, -1.0) :
             (i == 1) ? vec3(-1.0, -1.0,  1.0) :
             (i == 2) ? vec3(-1.0,  1.0, -1.0) :
                        vec3( 1.0,  1.0,  1.0);
    acc += k * mapDeepA(p + k * 0.065, t).x;
  }
  return normalize(acc);
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  vec3 ro = vec3(uMouse.x * 0.45, 0.15 + sin(t * 0.55) * 0.06 - uMouse.y * 0.22, 0.0 - uScroll * 0.8);
  vec3 rd = normalize(vec3(p.x, p.y - 0.02, 1.18));
  float yaw = uMouse.x * 0.20;
  float pitch = -uMouse.y * 0.14;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  vec3 beamDir = normalize(vec3(uMouse.x * 0.65 + 0.08, -uMouse.y * 0.45 - 0.05, 1.0));
  // 极窄的深海声呐切片（每次只切亮一小段曲面，绝不一次性曝光全貌！）
  float autoPing = fract(t * 0.075) * 58.0;
  float clickPing = uPulse * 60.0;
  float clickAlive = (1.0 - uPulse) * step(uPulse, 0.99);

  float dist = 0.0;
  vec2 hit = vec2(0.0);
  bool ok = false;
  vec3 pos = ro;
  float beamMist = 0.0;
  for(int i=0; i<96; i++){
    pos = ro + rd * dist;
    hit = mapDeepA(pos, t);
    if(dist > 0.8 && dist < 18.0){
      float cone = pow(max(dot(normalize(pos - ro), beamDir), 0.0), 14.0) * exp(-dist * 0.12);
      beamMist += cone * 0.032 * min(hit.x, 0.55);
    }
    if(hit.x < 0.022){ ok = true; break; }
    dist += clamp(hit.x * 0.82, 0.04, 1.35);
    if(dist > 64.0) break;
  }

  // 浓重深海远洋水雾（远海背景微微偏亮冷青，好让前方无边暗影巨体产生窒息级剪影反差！）
  float murkCloud = fbm(vec2(p.x * 1.8 + t * 0.04, p.y * 2.2 - t * 0.02));
  vec3 abyssTop = vec3(0.055, 0.245, 0.340) + vec3(0.018, 0.065, 0.090) * murkCloud;
  vec3 abyssMid = vec3(0.024, 0.115, 0.170);
  vec3 abyssBot = vec3(0.004, 0.014, 0.028);
  vec3 waterFog = mix(abyssBot, mix(abyssMid, abyssTop, smoothstep(-0.10, 0.62, rd.y)), smoothstep(-0.55, 0.15, rd.y));
  float faintRay = pow(0.5 + 0.5 * sin(p.x * 3.5 + t * 0.22), 3.0) * smoothstep(-0.1, 0.72, rd.y) * 0.09;
  waterFog += vec3(0.06, 0.28, 0.38) * faintRay;
  vec3 col = waterFog;

  if(ok){
    vec3 n = calcNorm(pos, t);
    float matId = hit.y;
    float inBeam = pow(max(dot(normalize(pos - ro), beamDir), 0.0), 12.0) * exp(-dist * 0.072);
    // 窄而清晰的声呐切面波纹（每次只切出一小段鳞甲弧面，绝不曝光全貌！）
    float pRing1 = exp(-abs(dist - autoPing) * 0.65) * 0.52;
    float pRing2 = exp(-abs(dist - clickPing) * 0.48) * 1.95 * clickAlive;
    float sonar = clamp(pRing1 + pRing2, 0.0, 2.0);

    if(matId > 1.5){
      float glacialX = mod(t * 0.12 + 48.0, 96.0) - 48.0;
      float lx = pos.x - glacialX;
      float ly = pos.y - 2.8 - sin(lx * 0.055 - t * 0.18) * 1.9;

      float gillBreath = 0.26 + 0.74 * pow(0.5 + 0.5 * sin(t * 0.65 - lx * 0.18), 2.0);
      float gx = fract((lx + 2.0) * 0.24) - 0.5;
      float inGillX = smoothstep(0.09, 0.02, abs(gx)) * smoothstep(13.0, 3.5, abs(lx + 1.0));
      float inGillY = smoothstep(3.0, 0.5, abs(ly + 0.8));
      float fogVeil = smoothstep(0.24, 0.72, fbm(vec2(lx * 0.18 - t * 0.08, ly * 0.22)));
      float gills = inGillX * inGillY * gillBreath * fogVeil;

      float eyePulse = 0.22 + 0.78 * clamp(sonar * 0.9 + pow(0.5 + 0.5 * sin(t * 0.35), 4.0) * 0.45, 0.0, 1.0);
      float eyeDist = length(vec2((lx - 7.8) * 0.78, ly + 0.3));
      float giantEye = smoothstep(1.25, 0.22, eyeDist) * smoothstep(0.16, 0.38, abs(lx - 7.8)) * eyePulse;

      float skinTex = 0.58 + 0.42 * fbm(vec2(lx * 0.35, ly * 0.42));
      float topLit = max(0.0, n.y);
      float rim = pow(1.0 - max(dot(n, -rd), 0.0), 2.8);

      // 吞噬背后海光的沉暗巨大墨影（让你清清楚楚“感觉到”头顶和远处压着一座活着的庞然黑山，却完全看不清它的轮廓边界！）
      vec3 shadowMass = waterFog * (0.20 + 0.16 * skinTex) + vec3(0.02, 0.10, 0.15) * topLit * 0.30;
      col = shadowMass;
      col += vec3(0.20, 0.86, 0.98) * sonar * (0.18 + 0.72 * rim + 0.30 * topLit) * skinTex;
      col += vec3(0.16, 0.82, 0.94) * gills * (0.62 + sonar * 1.0);
      col += vec3(0.95, 0.84, 0.48) * giantEye * 1.05;

      // 浓重流动远雾：让左右与顶部的边界自然融入黑海，只留隐隐约约的巨腹暗影与垂须！
      float edgeDissolve = smoothstep(0.18, 0.86, fbm(vec2(p.x * 2.0 + t * 0.05, p.y * 2.2)));
      float fog = clamp(1.0 - exp(-dist * 0.036) + edgeDissolve * 0.16, 0.0, 0.84);
      vec3 veiledFog = mix(waterFog * 0.52, waterFog * 0.92, smoothstep(-0.30, 0.50, p.y));
      col = mix(col, veiledFog, fog * (1.0 - clamp(sonar * 0.58 + gills * 0.62 + giantEye * 0.78, 0.0, 0.82)));
    } else {
      // 前景渺小断崖与锈蚀深海钢架观测塔
      float rockT = 0.68 + 0.32 * fbm(pos.xz * 2.2);
      vec3 baseC = vec3(0.042, 0.082, 0.108) * rockT;
      float diff = max(dot(n, normalize(vec3(0.2, 0.9, -0.3))), 0.0);
      col = baseC * (0.32 + 0.68 * diff) + vec3(0.55, 0.94, 0.98) * inBeam * (0.45 + 0.55 * max(dot(n, -rd), 0.0));
      col += vec3(0.20, 0.86, 0.98) * sonar * 0.55;
      float towerLight = exp(-length(pos - vec3(-3.15, 0.98, 7.2)) * 3.8) * (0.35 + 0.65 * step(0.45, fract(t * 0.65)));
      col += vec3(1.00, 0.18, 0.14) * towerLight * 1.85;
      float fog = 1.0 - exp(-dist * 0.076);
      col = mix(col, waterFog, fog * (1.0 - clamp(sonar * 0.45, 0.0, 0.65)));
    }
  }

  col += vec3(0.30, 0.80, 0.88) * beamMist * 1.55;
  // 缓缓飘落的深海雪 + 浓重深海漂浮微尘感
  for(int l=0; l<2; l++){
    float sc = l == 0 ? 10.0 : 19.0;
    vec2 sUv = p * sc + vec2(sin(t * 0.3 + float(l)*2.0 + p.y * 2.2) * 0.28, t * (0.24 + float(l)*0.16));
    vec2 sid = floor(sUv), sf = fract(sUv) - 0.5;
    float sr = hash(sid + float(l)*13.7);
    if(sr > 0.86){
      vec2 off = (vec2(hash(sid+2.1), hash(sid+8.4)) - 0.5) * 0.55;
      float flk = smoothstep(0.17, 0.0, length(sf - off));
      col += vec3(0.60, 0.90, 0.96) * flk * (0.24 + beamMist * 2.4);
    }
  }

  float portV = smoothstep(1.18, 0.62, length(p * vec2(0.82, 1.05)));
  col *= 0.58 + 0.42 * portV;

  float _uKeep = (uPulsePos.x) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
}
