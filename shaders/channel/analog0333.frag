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
  float v=0.0, a=0.5;
  for(int i=0;i<4;i++){ v+=a*noise(p); p=p*2.04+vec2(4.3,-2.1); a*=0.5; }
  return v;
}

float digit3x5(int d, vec2 c) {
  float cx = floor(c.x + 0.5);
  float cy = floor(c.y + 0.5);
  if (cx < 0.0 || cx > 2.0 || cy < 0.0 || cy > 4.0) return 0.0;
  float r = 4.0 - cy;
  if (d == 0) {
    return (r == 0.0 || r == 4.0 || cx == 0.0 || cx == 2.0) ? 1.0 : 0.0;
  } else if (d == 3) {
    return (r == 0.0 || r == 2.0 || r == 4.0 || cx == 2.0) ? 1.0 : 0.0;
  } else if (d == 10) {
    return (cx == 1.0 && (r == 1.0 || r == 3.0)) ? 1.0 : 0.0;
  }
  return 0.0;
}

float drawClock0333(vec2 uv) {
  vec2 origin = vec2(0.76, 0.84);
  vec2 cell = vec2(0.0085, 0.0155);
  vec2 rel = (uv - origin) / cell;
  if (rel.y < 0.0 || rel.y >= 5.0 || rel.x < 0.0 || rel.x >= 20.0) return 0.0;
  int chIdx = int(floor(rel.x / 4.0));
  vec2 c = vec2(floor(mod(rel.x, 4.0)), floor(rel.y));
  if (chIdx == 0) return digit3x5(0, c);
  if (chIdx == 1) return digit3x5(3, c);
  if (chIdx == 2) return digit3x5(10, c);
  if (chIdx == 3) return digit3x5(3, c);
  if (chIdx == 4) return digit3x5(3, c);
  return 0.0;
}

void main(){
  vec2 uv = vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) / uRes;
  float t = uTime;

  // 老式 CRT 微枕形曲屏畸变（极具真实显像管味道！）
  vec2 cc = uv - 0.5;
  float r2 = dot(cc, cc);
  vec2 cuv = 0.5 + cc * (1.0 + r2 * 0.24);
  if(cuv.x < 0.0 || cuv.x > 1.0 || cuv.y < 0.0 || cuv.y > 1.0){
    fragColor = vec4(0.01, 0.012, 0.015, 1.0);
    return;
  }

  // 鼠标像拧模拟天线调频 + 点击触发强烈信号劫持！
  float hijack = (1.0 - uPulse) * step(uPulse, 0.99);
  float autoGlitch = step(0.92, hash(vec2(floor(t * 4.5), 1.9))) * 0.55;
  float tuneNoise = abs(uMouse.x) * 0.35 + hijack * 1.15 + autoGlitch;

  // 滚动的 VHS 水平磁头撕裂跟踪条
  float rollY = fract(-t * 0.14);
  float tearBand = exp(-abs(cuv.y - rollY) * 26.0);
  float lineJitter = (hash(vec2(floor(cuv.y * 95.0), floor(t * 24.0))) - 0.5) * (0.008 + 0.045 * tearBand + 0.07 * hijack);
  vec2 suv = vec2(fract(cuv.x + lineJitter), cuv.y);
  vec2 p = (suv - 0.5) * vec2(uRes.x / uRes.y, 1.0);

  // ── 画面 A：被幽灵信号渗入的深夜孤山、巨型苍白冷月与电视发射塔剪影（Local 58 经典美学！）──
  float moonR = length(p - vec2(-0.18 + uMouse.x * 0.08, 0.14 - uMouse.y * 0.05));
  float moonDisc = smoothstep(0.165, 0.155, moonR);
  float moonCrater = 0.78 + 0.22 * fbm(p * 16.0);
  float moonHalo = exp(-moonR * 4.2) * 0.42;

  // 夜空阴冷微青雾云
  float clouds = fbm(vec2(p.x * 2.4 + t * 0.03, p.y * 3.8));
  vec3 nightScene = mix(vec3(0.03, 0.04, 0.06), vec3(0.11, 0.15, 0.18), clouds * 0.8)
                  + vec3(0.75, 0.84, 0.88) * moonHalo
                  + vec3(0.95, 0.97, 0.94) * moonDisc * moonCrater;

  // 远处起伏的黑色山脊剪影
  float mtnH = -0.18 + 0.14 * sin(p.x * 2.2 + 0.6) + 0.07 * fbm(vec2(p.x * 4.5, 1.0));
  float mtn = smoothstep(mtnH + 0.008, mtnH - 0.008, p.y);
  nightScene = mix(nightScene, vec3(0.015, 0.020, 0.026), mtn);

  // 右侧山巅矗立的诡异钢铁广播发射塔剪影 + 缓缓明灭的孤寂红灯！
  float tx = p.x - 0.28;
  float towerH = 0.22;
  float towerW = mix(0.042, 0.004, clamp((p.y - (-0.16)) / (towerH - (-0.16)), 0.0, 1.0));
  float inTower = step(abs(tx), towerW) * step(-0.22, p.y) * step(p.y, towerH);
  // 塔身内部交叉桁架镂空感
  float truss = step(0.35, abs(sin((p.y * 55.0 + tx * 90.0))) * abs(sin((p.y * 55.0 - tx * 90.0))));
  float towerMask = inTower * (1.0 - truss * 0.55) + step(abs(tx), 0.0045) * step(-0.22, p.y) * step(p.y, towerH + 0.06);
  nightScene = mix(nightScene, vec3(0.01, 0.012, 0.016), clamp(towerMask, 0.0, 1.0));
  // 塔顶孤寂闪烁的血红航空警示灯
  float redBeacon = exp(-length(p - vec2(0.28, towerH + 0.06)) * 28.0) * (0.45 + 0.55 * sin(t * 3.2));
  nightScene += vec3(1.00, 0.16, 0.14) * redBeacon * 1.45;

  // ── 画面 B：褪色幽灵般的 90 年代停播检验图（圆环 + 十字准线 + 顶部褪色彩条）──
  vec3 testCard = vec3(0.08, 0.09, 0.10);
  // 顶部褪色 SMPTE 彩条带
  if(suv.y > 0.84){
    float bi = floor(suv.x * 7.0);
    vec3 barCol = bi < 1.0 ? vec3(0.75,0.75,0.72) :
                  bi < 2.0 ? vec3(0.72,0.70,0.16) :
                  bi < 3.0 ? vec3(0.18,0.68,0.70) :
                  bi < 4.0 ? vec3(0.18,0.64,0.22) :
                  bi < 5.0 ? vec3(0.66,0.20,0.66) :
                  bi < 6.0 ? vec3(0.70,0.18,0.18) : vec3(0.18,0.24,0.72);
    testCard = barCol * 0.55;
  }
  // 经典广播同心圆与十字校验网格
  float gridL = smoothstep(0.006, 0.001, min(abs(fract(p.x * 6.0 + 0.5) - 0.5), abs(fract(p.y * 6.0 + 0.5) - 0.5)) / 6.0);
  float circleL = smoothstep(0.008, 0.002, abs(length(p) - 0.32));
  float crossL  = smoothstep(0.005, 0.001, min(abs(p.x), abs(p.y))) * step(length(p), 0.36);
  testCard += vec3(0.45, 0.50, 0.52) * clamp(gridL * 0.25 + circleL * 0.72 + crossL * 0.55, 0.0, 1.0);

  // 诡异双重曝光融合：平时测试卡与月夜信号塔鬼魅叠影，信号劫持/脉冲时转成令人发毛的异常红白强对比画面！
  float blendRatio = clamp(0.28 + 0.14 * sin(t * 0.55) + uMouse.y * 0.22, 0.12, 0.58);
  vec3 col = mix(nightScene, testCard, blendRatio);

  // 信号劫持脉冲瞬间：异常高反差血月与强烈雪花电波撕裂！
  if(hijack > 0.02){
    vec3 anomaly = mix(vec3(0.04, 0.01, 0.02), vec3(1.0, 0.22, 0.24), smoothstep(0.12, 0.65, dot(nightScene, vec3(0.33))));
    float flash = step(0.42, sin(uPulse * 42.0) * 0.5 + 0.5) * hijack;
    col = mix(col, anomaly, flash * 0.85);
  }

  // 细腻模拟雪花噪点与水平白噪丝
  float snow = hash(floor(suv * vec2(220.0, 130.0)) + floor(t * 30.0));
  float snowAmt = clamp(0.16 + tearBand * 0.45 + tuneNoise * 0.32, 0.12, 0.72);
  col = mix(col, vec3(snow * 0.85), snowAmt * 0.46);
  // 水平跟踪亮线
  col += vec3(0.75, 0.85, 0.90) * tearBand * (0.28 + 0.45 * hash(vec2(floor(t*30.0), floor(suv.y*60.0))));

  // 清晰绿色/暖白老式录像机 "03:33" 荧光时间码 OSD（冒号每秒闪烁！）
  float clockPix = drawClock0333(cuv);
  float colonBlink = (cuv.x > 0.82 && cuv.x < 0.86) ? step(0.24, fract(t * 0.8)) : 1.0;
  col = mix(col, vec3(0.86, 1.00, 0.88), clockPix * colonBlink * 0.94);
  // 左上角 REC 红点闪烁
  float recDot = smoothstep(0.016, 0.008, length((cuv - vec2(0.06, 0.88)) * vec2(uRes.x/uRes.y, 1.0))) * step(0.45, fract(t * 0.85));
  col = mix(col, vec3(1.0, 0.16, 0.14), recDot);

  // CRT 显像管扫描线与四角玻璃阴影
  float scan = 0.86 + 0.14 * sin(cuv.y * 280.0);
  col *= scan;

  float _uKeep = (uScroll + uPulsePos.x) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
}
