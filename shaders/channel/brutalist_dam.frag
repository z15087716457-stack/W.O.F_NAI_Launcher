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

float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }
float noise(vec2 p){
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p){
  float v = 0.0, a = 0.5;
  mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
  for(int i = 0; i < 4; i++){
    v += a * noise(p);
    p = m * p * 2.02 + vec2(3.1, -1.7);
    a *= 0.5;
  }
  return v;
}
float sdBox(vec3 p, vec3 b){ vec3 q = abs(p) - b; return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0); }
vec2 opU(vec2 a, vec2 b){ return a.x < b.x ? a : b; }

// 材质ID: 1=粗野巨坝清水混凝土, 2=峡谷暗湿玄武岩崖壁, 3=白沫泄洪飞瀑, 4=坝顶航标红灯, 5=深槽检修微光窗
vec2 mapDam(vec3 p){
  // 1) 巨型阶梯斜坡粗野主义重力坝主体（宽横跨峡谷，向下呈压迫斜坡外扩）
  float slopeZ = 10.5 - max(0.0, 9.0 - p.y) * 0.28 + pow(abs(p.x) * 0.052, 2.0) * 1.4;
  float damFace = slopeZ - p.z;
  float damTop = p.y - 9.2;
  float damMain = max(damFace, damTop);

  // 坝顶悬挑公路护栏与混凝土齿槽
  float crown = sdBox(vec3(p.x, p.y - 9.05, p.z - (slopeZ - 0.45)), vec3(32.0, 0.55, 0.72));
  damMain = min(damMain, crown);

  // 巨型竖向扶壁肋柱（周期 4.6m，营造强烈粗野几何秩序与尺度压迫）
  float ribPer = 4.6;
  float qx = mod(p.x + ribPer * 0.5, ribPer) - ribPer * 0.5;
  float ribId = floor((p.x + ribPer * 0.5) / ribPer);
  float ribW = 0.68 + max(0.0, 8.5 - p.y) * 0.025;
  float buttress = sdBox(vec3(qx, p.y + 4.0, p.z - (slopeZ - 0.55)), vec3(ribW, 13.4, 1.05));
  damMain = min(damMain, buttress);

  // 中上部深嵌泄洪闸口凹槽（仅在中央 3 个开间：ribId = -1, 0, 1）
  float inCenterBays = step(abs(p.x), 7.2);
  if(inCenterBays > 0.5){
    float bayQx = mod(p.x, ribPer) - ribPer * 0.5;
    float sluiceCut = sdBox(vec3(bayQx, p.y - 4.6, p.z - (slopeZ - 0.6)), vec3(1.18, 2.15, 2.2));
    damMain = max(damMain, -sluiceCut);
  }

  // 水平检修栈桥挑梁（上下两道细长几何勒脚）
  float ledge1 = sdBox(vec3(p.x, p.y - 1.2, p.z - (slopeZ - 0.75)), vec3(28.0, 0.28, 0.65));
  float ledge2 = sdBox(vec3(p.x, p.y - 6.8, p.z - (slopeZ - 0.45)), vec3(28.0, 0.24, 0.55));
  damMain = min(damMain, min(ledge1, ledge2));

  // 右侧坝顶肩部矗立的粗野主义控制塔（稳稳立于坝顶天际线上，清晰剪影与阴云形成强烈对比！）
  float ctrlTower = sdBox(vec3(p.x - 8.8, p.y - 10.65, p.z - 11.4), vec3(2.25, 1.85, 1.85));
  float towerSlit = sdBox(vec3(p.x - 8.8, p.y - 11.35, p.z - 9.65), vec3(1.55, 0.28, 0.55));
  ctrlTower = max(ctrlTower, -towerSlit);
  damMain = min(damMain, ctrlTower);

  // 坝壁左翼深嵌的巨型暗黑引水检修拱槽（增加粗野建筑体块层次）
  float intakeCut = sdBox(vec3(p.x + 11.4, p.y - 4.2, p.z - (slopeZ - 0.5)), vec3(1.55, 1.85, 1.8));
  damMain = max(damMain, -intakeCut);

  vec2 res = vec2(damMain, 1.0);

  // 2) 中央 3 个泄洪闸口奔涌而下的白瀑水柱（向下渐散成雾）
  if(abs(p.x) < 7.2 && p.y < 5.6 && p.y > -12.0){
    float bayQx = mod(p.x, ribPer) - ribPer * 0.5;
    float fallDrop = max(0.0, 4.8 - p.y);
    float jetZ = slopeZ - 0.25 - sqrt(fallDrop) * 0.52;
    float foamNoise = (fbm(vec2(p.x * 1.4, p.y * 0.55 + uFlow * 2.8)) - 0.5) * (0.28 + fallDrop * 0.03);
    float wWidth = 1.04 + fallDrop * 0.025;
    float jet = sdBox(vec3(bayQx, p.y + 3.0, p.z - jetZ + foamNoise), vec3(wWidth, 8.2, 0.36 + fallDrop * 0.02));
    res = opU(res, vec2(jet, 3.0));
  }

  // 3) 两侧陡峭幽暗的峡谷岩壁（留出宽广天际让控制塔独立挺立）
  float canyonHalf = 16.5 + 0.38 * p.y + 1.8 * fbm(vec2(p.z * 0.14, p.y * 0.16));
  float wallL = p.x + canyonHalf + 1.6 * sin(p.z * 0.18 + 0.5);
  float wallR = canyonHalf - p.x + 1.4 * cos(p.z * 0.15 - 0.8);
  float cliff = min(wallL, wallR);
  res = opU(res, vec2(cliff, 2.0));

  // 4) 坝顶周期排列的微型红色航空警示灯（赋予巨构惊人尺度对比！）
  float bQx = mod(p.x + ribPer * 0.5, ribPer) - ribPer * 0.5;
  float beacon = length(vec3(bQx, p.y - 9.82, p.z - (slopeZ - 0.72))) - 0.14;
  float towerBeacon = length(vec3(p.x - 8.8, p.y - 12.78, p.z - 11.2)) - 0.17;
  res = opU(res, vec2(min(beacon, towerBeacon), 4.0));

  // 5) 控制塔观察窗冷白微光（深嵌在控制塔混凝土凹槽内）
  float winGlow = sdBox(vec3(p.x - 8.8, p.y - 11.35, p.z - 10.05), vec3(1.42, 0.20, 0.14));
  res = opU(res, vec2(winGlow, 5.0));

  return res;
}

vec3 calcNorm(vec3 p){
  vec3 acc = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 k = (i == 0) ? vec3( 1.0, -1.0, -1.0) :
             (i == 1) ? vec3(-1.0, -1.0,  1.0) :
             (i == 2) ? vec3(-1.0,  1.0, -1.0) :
                        vec3( 1.0,  1.0,  1.0);
    acc += k * mapDam(p + k * 0.028).x;
  }
  return normalize(acc);
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5 * uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  // 驻足高峡观景台斜望巨坝（略微退后并抬高天际留白，让整座控制塔、航标红灯与阴云天际完整呼吸！）
  vec3 ro = vec3(-8.4 + uMouse.x * 0.9, 6.4 - uMouse.y * 0.5, -13.2);
  vec3 target = vec3(1.8 + uMouse.x * 2.2, 5.4 - uMouse.y * 1.4, 9.5);
  vec3 fw = normalize(target - ro);
  vec3 rt = normalize(cross(vec3(0.0, 1.0, 0.0), fw));
  vec3 up = cross(fw, rt);
  vec3 rd = normalize(fw * 1.12 + rt * p.x + up * p.y);

  // 阴沉苍冷高峡云天
  float skyY = clamp(rd.y * 1.6 + 0.18, 0.0, 1.0);
  vec3 skyCol = mix(vec3(0.46, 0.52, 0.56), vec3(0.20, 0.25, 0.30), smoothstep(0.0, 0.85, skyY));
  float cl = fbm(vec2(rd.x * 3.2 - t * 0.025, rd.z * 2.4 + rd.y * 3.5));
  skyCol = mix(skyCol, vec3(0.64, 0.70, 0.73), smoothstep(0.46, 0.78, cl) * 0.45 * smoothstep(-0.05, 0.35, rd.y));

  // 穿透云隙的苍冷斜光轴
  float godRay = smoothstep(0.55, 0.92, sin(rd.x * 4.5 + rd.y * 1.8 - t * 0.12)) * smoothstep(-0.1, 0.45, rd.y);
  skyCol += vec3(0.18, 0.22, 0.24) * godRay * (0.45 + 0.25 * sin(t * 0.25));

  vec3 fogCol = vec3(0.42, 0.49, 0.53);
  vec3 col = skyCol;

  // 点击引发的 3 槽位泄洪涌浪与坝顶灯链脉冲
  float surgeBoost = clamp(uEnergy * 0.55, 0.0, 0.85);
  float dist = 0.0;
  vec2 hit = vec2(0.0);
  bool ok = false;
  vec3 pos = ro;

  for(int i = 0; i < 88; i++){
    pos = ro + rd * dist;
    hit = mapDam(pos);
    if(hit.x < 0.024){ ok = true; break; }
    dist += clamp(hit.x * 0.78, 0.06, 1.35);
    if(dist > 62.0) break;
  }

  if(ok){
    vec3 n = calcNorm(pos);
    vec3 sunDir = normalize(vec3(-0.55, 0.72, -0.42));
    float diff = max(dot(n, sunDir), 0.0);
    float ao = clamp((mapDam(pos + n * 0.85).x / 0.85) * 0.65 + 0.35, 0.22, 1.0);

    if(hit.y < 1.5){
      // 粗野主义清水混凝土巨坝：浇筑水平模板缝 + 对拉螺栓孔 + 潮湿渗水暗痕
      float liftSeam = smoothstep(0.035, 0.0, abs(fract(pos.y * 0.72) - 0.5));
      float vertSeam = smoothstep(0.025, 0.0, abs(fract(pos.x * 0.435) - 0.5));
      float streak = smoothstep(0.42, 0.80, fbm(vec2(pos.x * 1.35, pos.y * 0.22)));
      float wetness = smoothstep(4.5, -5.0, pos.y) * 0.48 + streak * 0.24;
      float grain = 0.86 + 0.14 * fbm(vec2(pos.x * 1.1, pos.y * 1.1));

      vec3 conc = vec3(0.49, 0.52, 0.53) * grain * (1.0 - liftSeam * 0.16 - vertSeam * 0.10);
      conc = mix(conc, vec3(0.20, 0.24, 0.27), clamp(wetness, 0.0, 0.72));

      vec3 lit = vec3(0.24, 0.29, 0.33) * ao + vec3(0.68, 0.74, 0.76) * diff * ao * (0.85 + 0.15 * sin(t * 0.25));
      // 底部深渊雾气反光托亮
      lit += vec3(0.22, 0.28, 0.31) * max(0.0, -n.y) * 0.55;
      col = conc * lit;
    } else if(hit.y < 2.5){
      // 暗湿峡谷玄武岩崖壁
      float rock = fbm(vec2(pos.z * 0.55, pos.y * 0.65));
      vec3 rc = mix(vec3(0.11, 0.14, 0.16), vec3(0.23, 0.27, 0.29), rock);
      col = rc * (0.38 * ao + 0.65 * diff * ao);
    } else if(hit.y < 3.5){
      // 奔涌翻滚的泄洪白瀑（水流速度随点击涌浪平滑加速）
      float foam = fbm(vec2(pos.x * 1.8, pos.y * 0.95 + uFlow * 4.4));
      float foam2 = fbm(vec2(pos.x * 3.4 + 2.0, pos.y * 1.7 + uFlow * 6.2));
      float spray = clamp(foam * 0.62 + foam2 * 0.52 + surgeBoost * 0.25, 0.0, 1.0);
      vec3 waterBase = vec3(0.46, 0.58, 0.64);
      vec3 waterFoam = vec3(0.92, 0.96, 0.98);
      col = mix(waterBase, waterFoam, smoothstep(0.32, 0.74, spray));
    } else if(hit.y < 4.5){
      // 坝顶航标红灯（自主慢闪 + 点击灯链波纹扫过）
      float sweep = 0.0;
      for(int w = 0; w < 3; w++){
        vec4 wv = (w == 0) ? uW0 : ((w == 1) ? uW1 : uW2);
        if(wv.w > 0.001){
          float sweepX = -16.0 + wv.z * 32.0;
          sweep += exp(-abs(pos.x - sweepX) * 0.32) * wv.w;
        }
      }
      float blink = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(t * 2.2 + floor(pos.x * 0.22) * 1.1), 3.0);
      col = vec3(1.00, 0.20, 0.16) * (0.85 + blink * 0.75 + sweep * 0.95);
    } else {
      // 控制塔狭缝冷白微光
      col = vec3(0.84, 0.94, 0.98) * 1.25;
    }

    // 峡底沸腾翻涌的浓白雾海（吞没大坝底端，制造无底深渊尺度！）
    float abyssFog = smoothstep(0.8 + surgeBoost * 2.4, -7.8, pos.y);
    float mistTex = fbm(vec2(pos.x * 0.22 - t * 0.14, pos.z * 0.18 + t * 0.08));
    vec3 mistCol = vec3(0.68, 0.75, 0.78);
    col = mix(col, mistCol, clamp(abyssFog * (0.72 + 0.32 * mistTex), 0.0, 0.95));

    // 距离空气透视雾
    col = mix(col, fogCol, 1.0 - exp(-dist * 0.022));
  }

  // 画面下方横跨峡谷的漂浮白雾层（即使落在天空/深渊处也弥漫湿冷水汽）
  float lowMist = smoothstep(-0.14, -0.48, p.y);
  float lowTex = fbm(vec2(p.x * 3.2 - t * 0.06, p.y * 4.5 - t * 0.08));
  float mistBurst = clamp((uW0.w + uW1.w + uW2.w) * 0.22, 0.0, 0.35);
  col = mix(col, vec3(0.64, 0.72, 0.76), lowMist * (0.45 + 0.38 * lowTex + mistBurst));

  // 去掉平面剪贴感 2D 栏杆，保留纯粹磅礴的 3D 粗野大坝与深渊峡雾视野！
  float _uKeep = (uScroll) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
}
