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
  for(int i=0;i<5;i++){ v+=a*noise(p); p=m*p*2.02+vec2(7.1,-4.3); a*=0.5; }
  return v;
}

// 绘制一只极具压迫感的克苏鲁竖瞳古神之眼（支持主瞳 + 两侧副瞳！）
vec3 renderEldritchEye(vec2 p, vec2 center, float scale, vec2 gaze, float blink, float mouseNear, float t, out float maskOut){
  vec2 ep = (p - center) / scale;
  float openH = mix(0.25, 0.008, blink);
  float lidCurve = openH * max(0.0, 1.0 - (ep.x / 0.56) * (ep.x / 0.56));
  float inEye = smoothstep(lidCurve + 0.022, lidCurve - 0.018, abs(ep.y)) * step(abs(ep.x), 0.56);
  float lidRim = exp(-abs(abs(ep.y) - lidCurve) * 42.0) * smoothstep(0.60, 0.42, abs(ep.x));

  vec2 ip = ep - gaze;
  float ir = length(ip);
  float iAng = atan(ip.y, ip.x);
  float irisR = 0.21;

  vec3 res = vec3(0.0);
  if(inEye > 0.005){
    // 幽暗带病态微青血丝的古老巩膜
    float scleraShade = clamp(1.0 - dot(ep * vec2(1.45, 2.2), ep * vec2(1.45, 2.2)), 0.06, 1.0);
    float veins = smoothstep(0.62, 0.85, fbm(vec2(atan(ep.y, ep.x)*5.0, length(ep)*8.0)));
    vec3 sclera = mix(vec3(0.16, 0.24, 0.22), vec3(0.42, 0.16, 0.22), veins * 0.55) * scleraShade;
    vec3 eyeC = sclera;

    if(ir < irisR + 0.03){
      float fib = fbm(vec2(iAng * 8.0 + sin(ir * 22.0 + t * 0.6) * 0.45, ir * 14.0 - t * 0.35));
      float spokes = 0.52 + 0.48 * sin(iAng * 28.0 + fib * 6.0);
      float outerM = smoothstep(irisR + 0.012, irisR - 0.025, ir);
      float limbal = exp(-abs(ir - irisR) * 38.0);

      // 标志性克苏鲁海渊色板：幽渊毒翠绿 × 邪神金琥珀内环 × 深紫边缘！
      vec3 irisEdge = vec3(0.14, 0.08, 0.26);
      vec3 irisJade = vec3(0.12, 0.86, 0.66);
      vec3 irisGold = vec3(0.98, 0.82, 0.28);
      vec3 irisC = mix(irisEdge, irisJade, fib * spokes);
      irisC = mix(irisC, irisGold, exp(-abs(ir - 0.085) * 26.0) * 0.90);
      irisC *= 1.0 - limbal * 0.72;

      // 令人战栗的锐利爬虫/古神垂直竖瞳（鼠标越靠近中心，竖瞳收缩得越细如刀锋！）
      float slitW = mix(0.058, 0.024, mouseNear) * (1.0 + 0.08 * sin(t * 2.4));
      float slitH = 0.155;
      float slitD = length(vec2(ip.x / slitW, ip.y / slitH));
      float isPupil = smoothstep(1.06, 0.82, slitD);
      // 竖瞳深处微微旋转的虚空紫星斑
      vec3 voidPupil = vec3(0.01, 0.005, 0.02) + vec3(0.28, 0.12, 0.45) * pow(max(0.0, 1.0 - slitD), 3.0) * 0.4;
      irisC = mix(irisC, voidPupil, isPupil);

      // 潮湿诡异的深海反光高光点
      float catch1 = smoothstep(0.036, 0.006, length(ip - vec2(-0.055, 0.062)));
      float catch2 = smoothstep(0.018, 0.003, length(ip - vec2(0.058, -0.042)));
      irisC += vec3(0.86, 1.00, 0.96) * (catch1 * 1.15 + catch2 * 0.65);

      eyeC = mix(eyeC, irisC, outerM);
    }
    float topShadow = smoothstep(lidCurve, lidCurve - 0.10, ep.y);
    eyeC *= 0.36 + 0.64 * topShadow;
    res = eyeC * inEye;
  }
  // 幽绿微光肉质/石质眼睑边线
  res += vec3(0.24, 0.76, 0.62) * lidRim * 0.65;
  maskOut = clamp(inEye + lidRim * 0.7, 0.0, 1.0);
  return res;
}

void main(){
  vec2 uv = vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) / uRes;
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime * 0.55;

  // 点击触发沉重诡异的古神眨眼 + 不可名状现实波纹扭曲！
  float blinkClick = uPulse < 0.52 ? sin((uPulse / 0.52) * 3.14159) : 0.0;
  float autoCyc = mod(uTime, 10.5);
  float blinkAuto = autoCyc < 0.44 ? sin((autoCyc / 0.44) * 3.14159) : 0.0;
  float blink = clamp(max(blinkClick, blinkAuto), 0.0, 0.98);

  float ripD = length(p - uPulsePos * 0.45);
  float rip = sin((ripD - uPulse * 1.7) * 26.0) * exp(-abs(ripD - uPulse * 1.7) * 7.5) * (1.0 - uPulse) * step(uPulse, 0.99);
  p += normalize(p + vec2(1e-4)) * rip * 0.022;

  // 沉没拉莱耶海渊暗绿紫宇宙雾霭
  float fogN = fbm(p * 1.7 + vec2(t * 0.09, -t * 0.06));
  vec3 col = mix(vec3(0.012, 0.024, 0.030), vec3(0.05, 0.15, 0.16), fogN * exp(-length(p) * 0.75));
  // 环绕邪神的古老海渊星环光晕
  float haloR = length(p * vec2(0.88, 1.12));
  float sigilRing = exp(-abs(haloR - 0.47) * 24.0) * (0.45 + 0.55 * fbm(vec2(atan(p.y, p.x)*5.0 + t*0.2, t*0.35)));
  col += vec3(0.16, 0.78, 0.62) * sigilRing * 0.52;

  // ── 邪神主竖瞳 + 左右阴影中异步眨动的两只较小副眼！（纯正克苏鲁不可名状压迫感！）──
  vec2 sacc = vec2(sin(t * 1.8) * 0.012, cos(t * 1.4) * 0.008);
  vec2 gaze = vec2(clamp(uMouse.x * 0.18, -0.19, 0.19), clamp(-uMouse.y * 0.09, -0.10, 0.10)) + sacc;
  float mouseNear = exp(-length(uMouse) * 1.35);

  float mMain = 0.0;
  vec3 mainEye = renderEldritchEye(p, vec2(0.0, 0.08 - uScroll * 0.04), 0.92, gaze, blink, mouseNear, t, mMain);
  col = mix(col, mainEye, mMain * 0.96);

  // 左右两侧幽暗处若隐若现的不对称副眼（微滞后眨眼！）
  float subBlinkL = clamp(max(blinkClick * 0.85, (mod(uTime + 3.2, 10.5) < 0.40 ? sin((mod(uTime + 3.2, 10.5)/0.40)*3.14159) : 0.0)), 0.0, 0.98);
  float subBlinkR = clamp(max(blinkClick * 0.85, (mod(uTime + 6.4, 10.5) < 0.40 ? sin((mod(uTime + 6.4, 10.5)/0.40)*3.14159) : 0.0)), 0.0, 0.98);
  float mL = 0.0, mR = 0.0;
  vec3 eyeL = renderEldritchEye(p, vec2(-0.56, 0.24), 0.36, gaze * 0.85, subBlinkL, mouseNear, t + 1.4, mL);
  vec3 eyeR = renderEldritchEye(p, vec2( 0.54, -0.02), 0.34, gaze * 0.85, subBlinkR, mouseNear, t + 2.8, mR);
  col = mix(col, eyeL * 0.82, mL * 0.85);
  col = mix(col, eyeR * 0.82, mR * 0.85);

  // ── 前景缓慢蠕动的克苏鲁深渊触须群（4 条不对称巨型触手自四周蜿蜒伸入，带湿滑青绿边缘反光！）──
  float surge = (1.0 - uPulse) * step(uPulse, 0.99);
  for(int k=0; k<4; k++){
    float side = (k < 2) ? -1.0 : 1.0;
    float tier = (mod(float(k), 2.0) < 0.5) ? 1.0 : -1.0;
    float baseY = tier * 0.32 + float(k) * 0.05 - 0.10;
    float tx = (p.x - side * 0.92) * (-side); // 0 在画面边缘，越往中心越细
    float sway = sin(tx * 5.2 - t * (1.35 + float(k)*0.22 + surge * 2.0) + float(k)*1.7) * (0.09 + 0.06 * tx);
    float ty = p.y - (baseY + sway + tier * tx * 0.24);
    float rad = mix(0.115, 0.012, clamp(tx / 0.72, 0.0, 1.0)) * (0.90 + 0.14 * sin(tx * 28.0));
    float dTent = abs(ty) - rad;
    float inLen = smoothstep(0.76, 0.62, tx) * step(-0.15, tx);
    float maskT = smoothstep(0.015, -0.010, dTent) * inLen;
    if(maskT > 0.01){
      // 湿滑黑绿触手体积感 + 面向古神绿光的阴森边缘高光！
      float rimT = smoothstep(0.0, rad, abs(ty)) * smoothstep(0.5, -0.2, ty * tier);
      vec3 tentCol = vec3(0.015, 0.032, 0.034) + vec3(0.14, 0.56, 0.44) * pow(rimT, 1.6) * 0.72;
      col = mix(col, tentCol, maskT * 0.95);
    }
  }

  // ── 两侧倾斜的非欧几里得玄武岩残柱框景（拉莱耶石殿压迫感！）──
  float tiltL = p.x + 0.80 - p.y * 0.14;
  float tiltR = 0.82 - p.x - p.y * 0.12;
  float mono = clamp(smoothstep(0.12, -0.02, tiltL) + smoothstep(0.12, -0.02, tiltR), 0.0, 1.0);
  float monoRim = exp(-abs(tiltL - 0.03) * 42.0) + exp(-abs(tiltR - 0.03) * 42.0);
  col = mix(col, vec3(0.012, 0.020, 0.024), mono * 0.92);
  col += vec3(0.22, 0.68, 0.56) * monoRim * 0.42;

  // ── 下方漆黑神殿倒影池（映出邪神绿金竖瞳的幽暗涟漪倒影！）──
  if(uv.y < 0.22){
    float dy = 0.22 - uv.y;
    float wob = sin(dy * 88.0 - t * 2.8) * 0.018;
    float refEye = exp(-length(vec2(p.x + wob - gaze.x * 0.8, dy * 2.4)) * 4.2) * (1.0 - blink);
    vec3 waterC = vec3(0.008, 0.018, 0.022) + vec3(0.14, 0.68, 0.52) * refEye * 0.55
                + vec3(0.85, 0.72, 0.25) * pow(refEye, 2.5) * 0.35;
    col = mix(col, waterC, smoothstep(0.22, 0.19, uv.y));
    col += vec3(0.25, 0.72, 0.58) * exp(-dy * 85.0) * 0.32;
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
