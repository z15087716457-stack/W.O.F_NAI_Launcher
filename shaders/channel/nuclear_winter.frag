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
  float v=0.0, a=0.55; mat2 m=mat2(0.8,0.6,-0.6,0.8);
  for(int i=0;i<3;i++){ v+=a*noise(p); p=m*p*2.02+vec2(4.1,-2.9); a*=0.48; }
  return v;
}
float sdBox(vec3 p, vec3 b){ vec3 q=abs(p)-b; return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0); }
vec2 opU(vec2 a, vec2 b){ return a.x < b.x ? a : b; }

// 材质ID: 1=冷蓝冻雪灰烬大道, 2=粗野主义残破混凝土板楼, 3=空洞焦黑破窗内腔, 4=残桥/歪斜电杆/外露钢筋, 5=积雪半埋锈蚀废车残骸
vec2 mapWinter(vec3 p){
  // 1) 积满厚重冻雪与冻灰车辙的废墟主干道（两侧隆起瓦砾雪坡与碎路沿）
  float drifts = fbm(p.xz * 0.24) * 0.32 + smoothstep(2.7, 5.4, abs(p.x)) * (0.48 + 0.35 * noise(p.xz * 0.9));
  float ruts = -0.08 * exp(-pow((abs(p.x) - 1.05) * 3.0, 2.0));
  float curbStep = smoothstep(3.05, 3.22, abs(p.x)) * 0.14;
  float ground = p.y + 1.38 - drifts - ruts - curbStep;
  vec2 res = vec2(ground, 1.0);

  // 2) 道路两侧绵延的巨型残破苏式预制板楼群（带坍塌锯齿顶、深邃黑窗洞、悬挑混凝土阳台与外露细钢筋！）
  float zPer = 8.4;
  float zid = floor((p.z + zPer * 0.5) / zPer);
  float qz = mod(p.z + zPer * 0.5, zPer) - zPer * 0.5;
  float side = sign(p.x + 0.0001);
  float rnd = hash(vec2(zid, side * 7.3));
  float rnd2 = hash(vec2(zid + 13.1, side * 3.7));

  float bHeight = 5.4 + rnd * 5.0;
  float bSetback = 6.3 + rnd2 * 1.1;
  float crumble = (noise(vec2(p.z * 0.45, side * 5.0)) - 0.36) * 2.2 + sin(p.z * 0.72 + rnd * 6.0) * 0.65;
  vec3 bp = vec3(abs(p.x) - bSetback, p.y + 1.4 - (bHeight * 0.5), qz);
  float bOuter = sdBox(bp, vec3(2.35, bHeight * 0.5 + crumble * 0.5, 3.30));

  // 外立面粗野凸出阳台与层间混凝土腰线（建筑体块感立马拉满！）
  float balY = mod(p.y + 1.4 + 0.625, 2.50) - 1.25;
  float balcony = sdBox(vec3(abs(p.x) - (bSetback - 2.48), balY, mod(qz + 1.2, 2.4) - 1.2), vec3(0.28, 0.24, 0.78));
  float inBalZone = step(0.1, p.y) * step(p.y, bHeight - 2.6 + crumble * 0.4) * step(abs(qz), 2.75);
  if(inBalZone > 0.5) bOuter = min(bOuter, balcony);

  vec3 wp = vec3(abs(p.x) - (bSetback - 2.35), mod(p.y + 1.4, 1.25) - 0.625, mod(qz + 0.6, 1.2) - 0.6);
  float winHole = sdBox(wp, vec3(0.46, 0.36, 0.38));
  float inWinZone = step(-0.35, p.y) * step(p.y, bHeight - 2.3 + crumble * 0.4) * step(abs(qz), 2.85);
  float building = inWinZone > 0.5 ? max(bOuter, -winHole) : bOuter;
  float winBack = sdBox(bp - vec3(0.32, 0.0, 0.0), vec3(2.10, bHeight * 0.5 + crumble * 0.45, 3.05));
  res = opU(res, vec2(building, 2.0));
  res = opU(res, vec2(winBack, 3.0));

  // 3) 横跨大道半塌的混凝土高架残桥 + 断口处悬垂外露的弯曲钢筋刺！
  float bzPer = zPer * 3.0;
  float bqz = mod(p.z + bzPer * 0.5, bzPer) - bzPer * 0.5;
  float bridgeTilt = p.x * 0.14;
  float overpass = sdBox(vec3(p.x, p.y - 3.95 - bridgeTilt, bqz), vec3(6.2, 0.34, 0.92));
  float gapCut = sdBox(vec3(p.x - 0.45, p.y - 4.0, bqz), vec3(1.65, 1.3, 1.4));
  overpass = max(overpass, -gapCut);
  // 断桥裂口伸出的几根废墟钢筋剪影
  float rebar = sdBox(vec3(p.x - 0.45, p.y - 3.85 - sin(p.z * 4.0) * 0.08, mod(bqz + 0.18, 0.36) - 0.18), vec3(2.15, 0.045, 0.045));
  rebar = max(rebar, abs(bqz) - 0.85);
  res = opU(res, vec2(min(overpass, rebar), 4.0));

  // 4) 路边歪斜折断的混凝土老路灯电线杆
  float pzPer = 9.2;
  float pid = floor((p.z + pzPer * 0.5) / pzPer);
  float pqz = mod(p.z + pzPer * 0.5, pzPer) - pzPer * 0.5;
  float lean = (hash(vec2(pid, 9.1)) - 0.5) * 0.22;
  vec3 pp = vec3(abs(p.x) - 3.45 - (p.y + 1.4) * lean, p.y + 1.4, pqz);
  float pole = max(length(pp.xz) - 0.10, max(-pp.y, pp.y - 4.3));
  float arm  = sdBox(pp - vec3(-0.36, 4.02, 0.0), vec3(0.46, 0.055, 0.055));
  res = opU(res, vec2(min(pole, arm), 4.0));

  return res;
}

vec3 calcNorm(vec3 p){
  vec3 acc = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 k = (i == 0) ? vec3( 1.0, -1.0, -1.0) :
             (i == 1) ? vec3(-1.0, -1.0,  1.0) :
             (i == 2) ? vec3(-1.0,  1.0, -1.0) :
                        vec3( 1.0,  1.0,  1.0);
    acc += k * mapWinter(p + k * 0.015).x;
  }
  return normalize(acc);
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  float camZ = uFlow * 0.56 - uScroll * 1.6;
  vec3 ro = vec3(uMouse.x * 0.55, 0.12 - uMouse.y * 0.18 + sin(t * 0.9) * 0.022, camZ);
  vec3 rd = normalize(vec3(p.x, p.y + 0.04, 1.18));
  float yaw = uMouse.x * 0.20;
  float pitch = -uMouse.y * 0.12;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  float stormFlash = clamp(
    exp(-uW0.z * 4.5) * uW0.w +
    exp(-uW1.z * 4.5) * uW1.w +
    exp(-uW2.z * 4.5) * uW2.w, 0.0, 1.0);

  // 更有电影层次的核冬苍穹：冷铅蓝高空 × 病态淡硫磺灰黄地平线！
  vec3 skyTop = vec3(0.10, 0.135, 0.175);
  vec3 skyHor = vec3(0.42, 0.42, 0.37) + vec3(0.15, 0.18, 0.13) * stormFlash;
  float cloudN = fbm(vec2(rd.x * 2.4 + t * 0.025, rd.y * 4.5));
  vec3 fogCol = mix(skyHor, skyTop, smoothstep(-0.06, 0.50, rd.y)) + vec3(0.07, 0.07, 0.06) * cloudN;
  vec3 col = fogCol;

  // ── 远景工业废都天际线：主裂口双曲面冷却塔 + 右后方二号低矮副塔 + 裂口升起的淡淡灰烟 + 孤红航标！──
  // 1) 右后方更远更模糊的二号核冷却塔与断烟囱
  vec2 ct2 = vec2(rd.x - 0.17, rd.y + 0.03);
  float ct2W = 0.095 + (ct2.y - 0.13) * (ct2.y - 0.13) * 0.65 - ct2.y * 0.10;
  float ct2Mask = smoothstep(ct2W + 0.004, ct2W - 0.004, abs(ct2.x)) * step(-0.10, ct2.y) * smoothstep(0.195, 0.188, ct2.y);
  col = mix(col, mix(vec3(0.13, 0.15, 0.16), fogCol, 0.56 - stormFlash * 0.18), ct2Mask);

  // 2) 主裂口冷却塔裂口上方缓缓飘散的淡灰放射性余烟
  vec2 smUv = vec2((rd.x - 0.04) * 3.8 - (rd.y - 0.22) * 1.4, (rd.y - 0.22) * 3.2 - t * 0.18);
  float plume = exp(-pow((rd.x - 0.05 - max(0.0, rd.y - 0.20) * 0.42) * 9.0, 2.0))
              * smoothstep(0.16, 0.24, rd.y) * smoothstep(0.55, 0.24, rd.y) * fbm(smUv * 1.8);
  col = mix(col, vec3(0.24, 0.25, 0.26), plume * 0.42);

  // 3) 主裂口双曲面核冷却塔
  vec2 ctP = vec2(rd.x - 0.01, rd.y + 0.03);
  float ctY = ctP.y;
  float ctHalfW = 0.122 + (ctY - 0.17) * (ctY - 0.17) * 0.72 - ctY * 0.12;
  float blastNotch = 0.238 - smoothstep(-0.02, 0.09, ctP.x) * 0.068 + (noise(vec2(ctP.x * 32.0, 2.0)) - 0.5) * 0.020;
  float ctMask = smoothstep(ctHalfW + 0.004, ctHalfW - 0.004, abs(ctP.x)) * step(-0.10, ctY) * smoothstep(blastNotch + 0.005, blastNotch - 0.005, ctY);
  float ctShade = 0.65 + 0.35 * clamp(-ctP.x / max(0.05, ctHalfW), -1.0, 1.0);
  vec3 ctCol = mix(vec3(0.08, 0.095, 0.11), vec3(0.23, 0.24, 0.23), ctShade * 0.65);
  ctCol = mix(ctCol, fogCol, 0.32 - stormFlash * 0.22);
  col = mix(col, ctCol, ctMask);

  // 4) 远方高耸废弃铁塔与孤独闪烁的醒目红色航空警示灯
  float spire = smoothstep(0.0048, 0.0018, abs(rd.x + 0.14)) * step(-0.08, rd.y) * step(rd.y, 0.265);
  col = mix(col, mix(vec3(0.09, 0.105, 0.12), fogCol, 0.40), spire);
  float beaconPulse = 0.42 + 0.58 * pow(0.5 + 0.5 * sin(t * 2.4), 2.0);
  float dRed = length(vec2(rd.x + 0.14, rd.y - 0.268));
  col += vec3(1.00, 0.16, 0.10) * (exp(-dRed * 90.0) * 1.70 + exp(-dRed * 19.0) * 0.42) * beaconPulse;

  // ── 3D 光线步进残破板楼废墟大道 ──
  float dist = 0.0;
  vec2 hit = vec2(0.0);
  bool ok = false;
  vec3 pos = ro;
  for(int i=0; i<94; i++){
    pos = ro + rd * dist;
    hit = mapWinter(pos);
    if(hit.x < 0.010){ ok = true; break; }
    dist += clamp(hit.x * 0.78, 0.03, 0.75);
    if(dist > 48.0) break;
  }

  if(ok){
    vec3 n = calcNorm(pos);
    float ao = clamp((mapWinter(pos + n * 0.42).x / 0.42) * 0.65 + 0.35, 0.16, 1.0);
    vec3 sunDir = normalize(vec3(-0.45, 0.65, 0.55));
    float diff = max(dot(n, sunDir), 0.0);

    vec3 beamDir = normalize(vec3(uMouse.x * 0.48, -uMouse.y * 0.34 - 0.05, 1.0));
    float flashCone = pow(max(dot(normalize(pos - ro), beamDir), 0.0), 14.0) * exp(-dist * 0.14);

    // 远处某栋暗巷残楼里隐约跳动的一丝极微弱求生篝火暖光（冷暖对比绝妙！）
    vec3 firePos = vec3(-3.8, -0.7, floor(ro.z / 25.0 + 1.0) * 25.0);
    float dFire = length(pos - firePos);
    float fireFlick = 0.78 + 0.22 * sin(t * 9.5);
    vec3 fireGlow = vec3(1.00, 0.44, 0.12) * exp(-dFire * 0.45) * 0.85 * fireFlick;

    float snowCap = smoothstep(0.42, 0.78, n.y) * (0.65 + 0.35 * noise(pos.xz * 1.8));
    float grime = 0.72 + 0.28 * fbm(vec2(pos.y * 1.6, pos.z * 0.9 + pos.x * 0.5));
    float panelSeam = smoothstep(0.035, 0.0, abs(fract(pos.y * 0.8) - 0.5)) + smoothstep(0.03, 0.0, abs(fract(pos.z * 0.42) - 0.5));

    vec3 baseC;
    float mId = hit.y;
    if(mId < 1.5){
      // 冷钢蓝雪影 × 灰白核灰雪面（层次比纯灰高级得多！）
      baseC = mix(vec3(0.24, 0.28, 0.32), vec3(0.70, 0.73, 0.72), smoothstep(0.24, 0.72, fbm(pos.xz * 0.65) + 0.22));
    } else if(mId < 2.5){
      baseC = vec3(0.32, 0.34, 0.35) * grime * (1.0 - clamp(panelSeam, 0.0, 1.0) * 0.28);
      baseC = mix(baseC, vec3(0.68, 0.72, 0.73), snowCap * 0.84);
    } else if(mId < 3.5){
      float wSeed = hash(floor(vec2(pos.z * 0.83, pos.y * 0.8)));
      vec3 ember = wSeed > 0.972 ? vec3(0.55, 0.20, 0.06) * (0.7 + 0.3 * sin(t * 5.0 + wSeed * 30.0)) : vec3(0.0);
      baseC = vec3(0.032, 0.040, 0.048) + ember;
    } else {
      baseC = mix(vec3(0.21, 0.23, 0.24) * grime, vec3(0.64, 0.68, 0.68), snowCap * 0.76);
    }

    vec3 ambCol = vec3(0.24, 0.31, 0.37) * ao;
    vec3 keyCol = vec3(0.58, 0.58, 0.52) * diff * ao;
    vec3 lit = baseC * (ambCol + keyCol + vec3(0.95, 0.84, 0.64) * flashCone * 0.88 + fireGlow);
    lit += baseC * vec3(0.24, 0.28, 0.24) * stormFlash * 0.55;
    float fog = 1.0 - exp(-dist * (0.042 + uEnergy * 0.008));
    col = mix(lit, fogCol, fog);
  }

  // ── 歪斜电杆之间在核冬狂风中轻晃的下垂断电线剪影（极强末世废土质感！）──
  for(int sideW = 0; sideW < 2; sideW++){
    float wx = sideW == 0 ? -3.15 : 3.15;
    if(abs(rd.x) > 0.03 && rd.z > 0.12){
      float tw = (wx - ro.x) / rd.x;
      if(tw > 1.8 && tw < 26.0 && (!ok || tw < dist)){
        vec3 wp = ro + rd * tw;
        float span = fract((wp.z + 4.6) / 9.2) - 0.5;
        float sway = sin(t * 2.6 + floor(wp.z / 9.2) * 1.7) * 0.07 * (0.25 - span * span);
        float wireY = 2.60 - (0.25 - span * span) * 1.75 + sway;
        float wire = smoothstep(0.042, 0.014, abs(wp.y - wireY));
        col = mix(col, mix(vec3(0.07, 0.08, 0.09), fogCol, 1.0 - exp(-tw * 0.055)), wire * 0.78);
      }
    }
  }

  // ── 3 层斜吹核雪与零星飘灰余烬 ──
  float windSpd = 1.0 + uEnergy * 0.9;
  for(int s=0; s<3; s++){
    float sc = s == 0 ? 11.0 : (s == 1 ? 19.0 : 30.0);
    vec2 suv = p * sc + vec2(-uFlow * (1.2 + float(s) * 0.6) - uMouse.x * 1.5, uFlow * (2.2 + float(s) * 0.9));
    vec2 sid = floor(suv), sf = fract(suv) - 0.5;
    float r = hash(sid + float(s) * 19.3);
    if(r > 0.87){
      vec2 off = (vec2(hash(sid + 1.7), hash(sid + 8.3)) - 0.5) * 0.55;
      float flk = smoothstep(0.20, 0.02, length(sf - off));
      vec3 flkCol = r > 0.985 ? vec3(0.96, 0.44, 0.16) : vec3(0.78, 0.82, 0.84);
      col += flkCol * flk * (0.28 + float(s) * 0.08) * min(1.3, windSpd * 0.75);
    }
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
