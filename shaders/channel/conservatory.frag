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
  for(int i=0;i<4;i++){ v+=a*noise(p); p=m*p*2.02+vec2(4.2,-6.1); a*=0.5; }
  return v;
}
float sdBox(vec3 p, vec3 b){ vec3 q=abs(p)-b; return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0); }
vec2 opU(vec2 a, vec2 b){ return a.x < b.x ? a : b; }

// 材质ID: 1=石砖地面与两侧花池矮墙, 2=维多利亚深青铜铸铁拱架, 3=肆意生长的暗翠藤蔓与植物丛
vec2 mapGreenhouse(vec3 p){
  vec3 q = p;
  q.z = mod(p.z + 2.2, 4.4) - 2.2;
  float ax = abs(p.x);

  // 苔藓石板过道地面 + 两侧古典石雕植物台与高挑书架/花架底座
  float floorP = p.y + 1.48;
  float planter = sdBox(vec3(ax - 2.62, p.y + 0.96, q.z), vec3(0.88, 0.56, 2.25));
  float curb = sdBox(vec3(ax - 1.72, p.y + 1.32, q.z), vec3(0.14, 0.20, 2.25));
  vec2 res = vec2(min(floorP, min(planter, curb)), 1.0);

  // 高耸优雅的半圆拱形铸铁玻璃穹顶（严格裁去下半圆 y >= 0.65，无任何穿帮！）
  float archR = length(vec2(p.x * 0.80, p.y - 0.65));
  float ribZ = abs(q.z) - 0.085;
  float archRib = max(max(abs(archR - 2.65) - 0.08, ribZ), 0.65 - p.y);
  // 侧壁竖直铸铁窗柱 + 纵向水平横档（清晰勾勒玻璃花房格栅剪影！）
  float wallPost = sdBox(vec3(ax - 3.30, p.y - 0.10, q.z), vec3(0.11, 1.55, 0.10));
  float purlin1  = sdBox(vec3(ax - 2.42, p.y - 2.48, q.z), vec3(0.06, 0.06, 2.25));
  float purlin2  = sdBox(vec3(p.x, p.y - 3.30, q.z), vec3(0.09, 0.09, 2.25));
  float transBar = sdBox(vec3(ax - 3.30, p.y - 0.62, q.z), vec3(0.08, 0.08, 2.25));
  res = opU(res, vec2(min(min(archRib, wallPost), min(min(purlin1, purlin2), transBar)), 2.0));

  // 两侧从石槽蔓延出来的茂密野植与垂藤剪影（有机 FBM 轮廓，瞬间赋予废墟生命感！）
  float cid = floor((p.z + 2.2) / 4.4);
  float bushN = fbm(vec2(p.z * 0.95 + cid, p.y * 1.4)) * 0.58;
  float foliage = sdBox(vec3(ax - 2.48, p.y + 0.12, q.z), vec3(0.76, 0.72, 1.85)) - bushN;
  // 顶部倒垂下来的零星藤蔓
  float vineX = ax - 2.55;
  float vine = length(vec2(vineX, q.z - 0.65 * sin(cid * 3.1))) - (0.14 + 0.12 * sin(p.y * 4.5));
  vine = max(vine, 1.35 - p.y);
  res = opU(res, vec2(min(foliage, vine), 3.0));

  return res;
}

vec3 calcNorm(vec3 p){
  vec2 e = vec2(0.010, 0.0);
  return normalize(vec3(
    mapGreenhouse(p+e.xyy).x - mapGreenhouse(p-e.xyy).x,
    mapGreenhouse(p+e.yxy).x - mapGreenhouse(p-e.yxy).x,
    mapGreenhouse(p+e.yyx).x - mapGreenhouse(p-e.yyx).x
  ));
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime * 0.38;

  vec3 ro = vec3(uMouse.x * 0.45, -0.22 - uMouse.y * 0.18, t * 0.42 - uScroll * 1.2);
  vec3 rd = normalize(vec3(p.x, p.y + 0.08, 1.22));
  float yaw = uMouse.x * 0.22;
  float pitch = -uMouse.y * 0.14;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  // 低角度斜射落日（蜜糖暖金穿过右侧玻璃穹顶洒满整条花房过道！）
  vec3 sunDir = normalize(vec3(0.72 + uMouse.x * 0.28, 0.56, 0.38));

  float dist = 0.0;
  vec2 hit = vec2(0.0);
  bool ok = false;
  vec3 pos = ro;
  float sunShaft = 0.0;

  for(int i=0; i<82; i++){
    pos = ro + rd * dist;
    hit = mapGreenhouse(pos);
    // 沿视线累加穿过拱形玻璃肋条切出来的斜向暖金丁达尔光束！
    if(dist > 1.2 && dist < 24.0){
      float ribShadow = 0.5 + 0.5 * sin((pos.z - pos.y * 0.45) * 1.42 + pos.x * 0.65);
      float inHall = smoothstep(3.2, 0.8, abs(pos.x)) * smoothstep(-1.5, 1.8, pos.y);
      float dust = 0.55 + 0.45 * fbm(vec2(pos.z * 0.5 + t * 0.12, pos.y * 0.7 - t * 0.08));
      sunShaft += pow(ribShadow, 2.2) * inHall * dust * 0.015 * min(hit.x, 0.45);
    }
    if(hit.x < 0.007){ ok = true; break; }
    dist += clamp(hit.x * 0.84, 0.04, 0.65);
    if(dist > 32.0) break;
  }

  // 碎玻璃穹顶外是温柔的黄金日落晚霞（蜜桃橘过渡到暮色蓝紫！）
  float sunDot = max(dot(rd, sunDir), 0.0);
  vec3 skyCol = mix(vec3(0.95, 0.62, 0.36), vec3(0.24, 0.30, 0.48), smoothstep(-0.02, 0.68, rd.y));
  skyCol += vec3(1.00, 0.90, 0.62) * pow(sunDot, 6.0) * 0.95;
  // 残留半透明旧玻璃的微妙冷暖反光与灰尘雾感
  float glassPane = 0.08 * smoothstep(0.3, 0.8, fbm(rd.xz * 4.0 + rd.y * 3.0));
  vec3 col = skyCol + vec3(0.95, 0.82, 0.60) * glassPane;

  vec3 fogCol = vec3(0.62, 0.44, 0.34);

  if(ok){
    vec3 n = calcNorm(pos);
    float ao = clamp((mapGreenhouse(pos + n * 0.28).x / 0.28) * 0.68 + 0.32, 0.16, 1.0);
    float matId = hit.y;
    float diff = max(dot(n, sunDir), 0.0);
    // 拱顶铁肋在地面与花坛上投下的明暗条纹光斑！
    float sunStripe = smoothstep(0.15, 0.85, 0.5 + 0.5 * sin((pos.z - pos.y * 0.45) * 1.42 + pos.x * 0.5));

    if(matId > 2.5){
      // 肆意野生的暗翡翠藤蔓与叶片（受斜阳边缘透出温暖嫩绿背光！）
      float leafN = fbm(pos.yz * 4.5 + pos.x * 2.0);
      vec3 darkLeaf = vec3(0.08, 0.20, 0.13);
      vec3 litLeaf  = vec3(0.34, 0.52, 0.20);
      float sss = pow(sunDot, 3.0) * 0.55;
      col = mix(darkLeaf, litLeaf, diff * sunStripe * 0.75 + leafN * 0.35) * ao;
      col += vec3(0.86, 0.68, 0.26) * sss * (0.4 + 0.6 * leafN);
    } else if(matId > 1.5){
      // 深古铜绿锈蚀维多利亚铸铁拱架（强烈逆光剪影 + 暖金金属高光边！）
      float rim = pow(1.0 - max(dot(n, -rd), 0.0), 2.4);
      col = vec3(0.09, 0.12, 0.12) * ao + vec3(1.00, 0.72, 0.38) * (diff * 0.35 + rim * 0.65);
    } else {
      // 过道青苔碎石砖（映着斜阳暖金条纹光影！）
      vec2 tg = abs(fract(pos.xz * 1.25) - 0.5);
      float seam = 1.0 - smoothstep(0.45, 0.492, max(tg.x, tg.y)) * 0.30;
      float moss = smoothstep(0.46, 0.74, fbm(pos.xz * 1.6));
      vec3 stone = mix(vec3(0.34, 0.31, 0.29), vec3(0.16, 0.28, 0.16), moss * 0.72) * seam;
      vec3 amb = vec3(0.24, 0.26, 0.34) * ao;
      vec3 sun = vec3(1.00, 0.74, 0.40) * diff * sunStripe * 1.45;
      col = stone * (amb + sun);
    }

    float fog = 1.0 - exp(-dist * 0.056);
    col = mix(col, fogCol, fog);
  }

  // 叠加斜向蜜糖金体积光柱 + 暖阳悬浮尘埃微粒（点击吹起金色尘暴风旋！）
  float gust = (1.0 - uPulse) * step(uPulse, 0.99);
  col += vec3(1.00, 0.80, 0.48) * sunShaft * (1.45 + gust * 0.85);

  vec2 dUv = p * 12.0 + vec2(t * (0.35 + gust * 2.2) + sin(p.y * 3.0) * 0.3, -t * 0.28);
  vec2 dId = floor(dUv), dF = fract(dUv) - 0.5;
  float dr = hash(dId + 8.1);
  if(dr > 0.84){
    vec2 off = (vec2(hash(dId+1.9), hash(dId+5.3)) - 0.5) * 0.5;
    float mote = smoothstep(0.18, 0.0, length(dF - off)) * (0.45 + 0.55 * sin(t * 2.8 + dr * 30.0));
    col += vec3(1.00, 0.92, 0.66) * mote * (0.85 + gust * 1.05);
  }

  float _uKeep = (uPulsePos.x) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
}
