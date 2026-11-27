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
  for(int i=0;i<4;i++){ v+=a*noise(p); p=m*p*2.02+vec2(7.3,-2.9); a*=0.5; }
  return v;
}
float sdBox(vec3 p, vec3 b){ vec3 q=abs(p)-b; return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0); }
mat2 rot2(float a){ float c=cos(a), s=sin(a); return mat2(c,-s,s,c); }
vec2 opU(vec2 a, vec2 b){ return a.x < b.x ? a : b; }

// 材质ID: 1=灯塔岩礁与塔身, 2=灯塔发光玻璃灯室, 3=雾中搁浅倾斜巨轮船体
vec2 mapSeaScene(vec3 p){
  // 1) 左侧礁石上的孤寂灯塔 (位置 x=-3.1, z=9.8)
  vec3 lp = p - vec3(-3.1, -1.0, 9.8);
  float rock = length(vec3(lp.x * 0.72, (lp.y + 0.35) * 1.4, lp.z * 0.72)) - (1.45 + 0.25 * fbm(lp.xz * 1.5));
  // 略带锥度的复古混凝土灯塔塔身 (y 从 0 到 3.25)
  float taper = mix(0.56, 0.34, clamp(lp.y / 3.25, 0.0, 1.0));
  float tower = max(length(lp.xz) - taper, max(-lp.y, lp.y - 3.25));
  float gallery = max(length(lp.xz) - 0.50, abs(lp.y - 3.28) - 0.09);
  float roof = max(length(lp.xz) - mix(0.44, 0.04, clamp((lp.y - 3.82)/0.50, 0.0, 1.0)), max(3.82 - lp.y, lp.y - 4.32));
  vec2 res = vec2(min(min(rock, tower), min(gallery, roof)), 1.0);

  // 灯塔发光灯室 (y 在 3.35..3.82)
  float lantern = max(length(lp.xz) - 0.33, abs(lp.y - 3.58) - 0.24);
  res = opU(res, vec2(lantern, 2.0));

  // 2) 右侧浓雾中侧身倾斜搁浅的庞大锈蚀万吨巨轮！(长侧影 + 尖船艏 + 多层舰桥 + 斜烟囱!)
  vec3 sp = p - vec3(2.95, -0.52, 16.0);
  sp.xz = rot2(-1.05) * sp.xz;
  sp.xy = rot2(0.18) * sp.xy;
  float bowTaper = clamp(1.0 - max(0.0, (-sp.z - 1.6) / 3.8), 0.16, 1.0);
  float hull = sdBox(vec3(sp.x / bowTaper, sp.y, sp.z), vec3(1.12, 1.05, 5.2)) * bowTaper;
  float bridge1 = sdBox(sp - vec3(0.0, 1.48, 2.05), vec3(0.92, 0.62, 1.55));
  float bridge2 = sdBox(sp - vec3(0.0, 2.25, 2.25), vec3(0.66, 0.44, 0.96));
  float funnel = sdBox(sp - vec3(0.0, 2.88, 1.25), vec3(0.32, 0.76, 0.48));
  float mast = sdBox(sp - vec3(0.0, 2.25, -2.45), vec3(0.06, 1.55, 0.06));
  float crane = sdBox(sp - vec3(0.0, 1.65, -0.55), vec3(0.08, 0.95, 0.08));
  float ship = min(min(hull, min(bridge1, bridge2)), min(funnel, min(mast, crane)));
  res = opU(res, vec2(ship, 3.0));

  return res;
}

vec3 calcNorm(vec3 p){
  vec2 e = vec2(0.014, 0.0);
  return normalize(vec3(
    mapSeaScene(p+e.xyy).x - mapSeaScene(p-e.xyy).x,
    mapSeaScene(p+e.yxy).x - mapSeaScene(p-e.yxy).x,
    mapSeaScene(p+e.yyx).x - mapSeaScene(p-e.yyx).x
  ));
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  // 随海浪微微摇曳的海上瞭望视角
  float sway = sin(t * 0.75) * 0.03;
  vec3 ro = vec3(uMouse.x * 0.55, 0.55 + sway - uMouse.y * 0.20, -1.2 - uScroll * 0.8);
  vec3 rd = normalize(vec3(p.x, p.y - 0.02, 1.28));
  float yaw = uMouse.x * 0.18;
  float pitch = -uMouse.y * 0.12;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  // 灯塔旋转光束方向（默认在 t≈4.2 时正好缓缓扫向右侧搁浅巨轮，鼠标可手动微调照射方向！）
  vec3 beaconPos = vec3(-3.1, 2.58, 9.8);
  float sweepAng = sin(t * 0.48 - 1.35) * 0.68 + 0.42 + uMouse.x * 0.45;
  vec3 beamDir = normalize(vec3(cos(sweepAng), -0.14 - uMouse.y * 0.12, sin(sweepAng) * 0.85));

  // 点击发射的绯红海难信号弹（抛物线升空并在雾海中缓缓下坠！）
  float flareAlive = (1.0 - uPulse) * step(uPulse, 0.99);
  vec3 flarePos = vec3(0.4 + uPulsePos.x * 2.4, -0.4 + sin(uPulse * 3.14159) * 4.4, 11.5);
  float flarePow = flareAlive * smoothstep(0.0, 0.08, uPulse) * (0.85 + 0.15 * sin(t * 32.0));

  // 步进检测灯塔/巨轮 + 同时累加灯塔穿透海雾的体积光锥！
  float dist = 0.0;
  vec2 hit = vec2(0.0);
  bool ok = false;
  vec3 pos = ro;
  float volBeam = 0.0;
  for(int i=0; i<86; i++){
    pos = ro + rd * dist;
    if(pos.y < -1.10) break;
    hit = mapSeaScene(pos);
    // 累加灯塔体积旋转光柱（真实 3D 光锥穿越海雾！）
    if(dist > 2.0 && dist < 26.0){
      vec3 fromL = pos - beaconPos;
      float ld = length(fromL);
      if(ld > 0.45 && ld < 16.0){
        float align = max(dot(fromL / ld, beamDir), 0.0);
        float cone = pow(align, 14.0) * exp(-ld * 0.095);
        volBeam += cone * 0.055 * min(hit.x, 0.55);
      }
    }
    if(hit.x < 0.008){ ok = true; break; }
    dist += clamp(hit.x * 0.84, 0.05, 0.72);
    if(dist > 34.0) break;
  }

  // 阴沉苍蓝海雾天空
  float skyMist = fbm(vec2(rd.x * 3.0 + t * 0.04, rd.y * 5.0));
  vec3 fogCol = vec3(0.11, 0.17, 0.21) + vec3(0.14, 0.03, 0.04) * flarePow;
  vec3 skyCol = mix(fogCol, vec3(0.06, 0.10, 0.15), smoothstep(0.0, 0.55, rd.y)) + vec3(0.05, 0.08, 0.10) * skyMist;
  vec3 col = skyCol;

  float waterY = -1.08;
  float tSea = (waterY - ro.y) / (rd.y - 1e-5);
  bool hitSea = (rd.y < -0.002) && (tSea > 0.0) && (tSea < 34.0);

  if(ok && (!hitSea || dist < tSea)){
    vec3 n = calcNorm(pos);
    float matId = hit.y;
    vec3 toB = beaconPos - pos;
    float dB = length(toB);
    float bAlign = pow(max(dot(-toB / max(0.01, dB), beamDir), 0.0), 10.0);
    float bLit = bAlign * exp(-dB * 0.085) * max(dot(n, toB / max(0.01, dB)), 0.0);

    vec3 toF = flarePos - pos;
    float fLit = flarePow * exp(-length(toF) * 0.11) * (0.35 + 0.65 * max(dot(n, normalize(toF)), 0.0));

    if(matId > 2.5){
      // 搁浅巨轮锈蚀钢铁船体（平时藏在海雾里呈压迫感暗剪影，灯塔光束/信号弹扫过瞬间露出锈斑细节！）
      float rust = fbm(pos.zy * 1.4 + pos.x);
      vec3 hullCol = mix(vec3(0.14, 0.17, 0.20), vec3(0.42, 0.18, 0.12), smoothstep(0.42, 0.72, rust));
      col = hullCol * (vec3(0.18, 0.26, 0.30) + vec3(1.00, 0.86, 0.52) * bLit * 4.2 + vec3(1.00, 0.26, 0.22) * fLit * 3.0);
      float fog = 1.0 - exp(-dist * 0.068);
      // 强光束与信号弹可部分刺穿浓雾！
      col = mix(col, fogCol, fog * (1.0 - clamp(bLit * 1.5 + fLit * 0.9, 0.0, 0.65)));
    } else if(matId > 1.5){
      // 炽亮灯塔旋转玻璃灯室
      col = vec3(1.00, 0.94, 0.70) * 1.65;
    } else {
      // 灯塔风化白灰红条纹塔身与暗礁
      float band = step(0.45, fract(pos.y * 0.75)) * step(-0.5, pos.y);
      vec3 lhCol = pos.y < -0.45 ? vec3(0.12, 0.15, 0.17) : mix(vec3(0.62, 0.64, 0.62), vec3(0.48, 0.18, 0.16), band * 0.65);
      float topGlow = exp(-length(pos - beaconPos) * 0.55);
      col = lhCol * (vec3(0.20, 0.28, 0.32) + vec3(1.00, 0.88, 0.58) * topGlow * 1.2 + vec3(1.0, 0.28, 0.22) * fLit * 2.2);
      float fog = 1.0 - exp(-dist * 0.058);
      col = mix(col, fogCol, fog);
    }
  } else if(hitSea){
    // 涌动着的暗蓝灰北冰洋海面（映出灯塔暖黄水路反光与信号弹红芒！）
    vec3 wp = ro + rd * tSea;
    float w1 = sin(wp.x * 1.8 + t * 1.3 + noise(wp.xz * 0.7) * 2.0) * 0.055;
    float w2 = cos(wp.z * 2.4 - t * 1.6) * 0.045;
    vec3 wn = normalize(vec3(w1, 1.0, w2));
    float fres = pow(1.0 - max(dot(wn, -rd), 0.0), 3.0);

    vec3 deepSea = vec3(0.03, 0.07, 0.10);
    vec3 seaCol = mix(deepSea, skyCol * 1.15, clamp(0.24 + fres * 0.68, 0.0, 0.90));
    // 灯塔光束扫过海面留下的波光碎金反光
    vec3 refRd = reflect(rd, wn);
    vec3 toB = normalize(beaconPos - wp);
    float specB = pow(max(dot(refRd, toB), 0.0), 18.0) * exp(-length(beaconPos - wp) * 0.06);
    float beamSea = pow(max(dot(normalize(wp - beaconPos), beamDir), 0.0), 12.0) * exp(-length(wp - beaconPos) * 0.07);
    seaCol += vec3(1.00, 0.86, 0.52) * (specB * 1.35 + beamSea * 0.85);
    // 信号弹在浪尖上的猩红倒影
    float specF = pow(max(dot(refRd, normalize(flarePos - wp)), 0.0), 14.0) * flarePow;
    seaCol += vec3(1.00, 0.26, 0.20) * specF * 1.8;

    float fog = 1.0 - exp(-tSea * 0.062);
    col = mix(seaCol, fogCol, fog);
  }

  // 叠加灯塔 3D 体积旋转光束 + 灯室光晕
  col += vec3(1.00, 0.90, 0.62) * volBeam * 1.65;
  // 叠加飞行中的绯红求救信号弹光球与微烟雾晕！
  if(flarePow > 0.01 && rd.z > 0.1){
    float fz = flarePos.z - ro.z;
    vec3 fp = ro + rd * (fz / rd.z);
    float fd = length(fp.xy - flarePos.xy);
    col += vec3(1.00, 0.85, 0.72) * exp(-fd * fd * 45.0) * flarePow * 1.8;
    col += vec3(1.00, 0.22, 0.18) * exp(-fd * 1.45) * flarePow * 0.75;
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
