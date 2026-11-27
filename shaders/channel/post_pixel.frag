#version 460 core
#include <flutter/runtime_effect.glsl>

uniform sampler2D uScene;
uniform vec2 uRes;
uniform vec2 uFboRes;
uniform float uTime;
uniform float uDitherAmt;
uniform float uColorSteps;
uniform float uCrtAmt;
uniform float uBloomGain;
uniform float uPulse;
uniform float uGlitchKick;
out vec4 fragColor;

float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453123); }

float bayer2(vec2 a) {
  vec2 m = mod(floor(a), 2.0);
  return fract(m.x * 0.5 + m.y * m.y * 0.75);
}
float bayer4(vec2 p) {
  vec2 m = mod(floor(p), 4.0);
  return bayer2(floor(m * 0.5)) * 0.25 + bayer2(m) + (0.5 / 16.0);
}

vec3 samplePix(vec2 pCoord){
  vec2 uv = (pCoord + 0.5) / uFboRes;
  return texture(uScene, clamp(uv, 0.001, 0.999)).rgb;
}
vec3 sampleSmooth(vec2 uv){
  return texture(uScene, clamp(uv, 0.001, 0.999)).rgb;
}

void main(){
  vec2 uv = FlutterFragCoord().xy / uRes;
  vec2 pixCoord = floor(uv * uFboRes);
  vec2 pixLocal = fract(uv * uFboRes);

  float pulseKick = smoothstep(0.0, 0.12, uPulse) * exp(-uPulse * 4.6) * step(uPulse, 0.98) * uGlitchKick;
  vec3 raw = samplePix(pixCoord);
  if(pulseKick > 0.08){
    float shift = max(1.0, floor(pulseKick * 1.6));
    raw.r = samplePix(pixCoord + vec2(shift, 0.0)).r;
    raw.b = samplePix(pixCoord - vec2(shift, 0.0)).b;
  }

  // 强感官 PS1 15-bit 有序色阶抖动（高对比深海渐变直接呈现出复古神作颗粒！）
  float b = bayer4(pixCoord) - 0.5;
  vec3 quant = floor(raw * uColorSteps + b * uDitherAmt + 0.5) / uColorSteps;
  vec3 col = mix(raw, clamp(quant, 0.0, 1.0), clamp(uDitherAmt, 0.0, 1.0));

  if(uCrtAmt > 0.05){
    float gridY = 1.0 - uCrtAmt * 0.080 * smoothstep(0.70, 1.0, abs(pixLocal.y - 0.5) * 2.0);
    float gridX = 1.0 - uCrtAmt * 0.036 * smoothstep(0.76, 1.0, abs(pixLocal.x - 0.5) * 2.0);
    col *= gridY * gridX;
  }

  vec2 r1 = vec2(5.5, 5.5) / uFboRes;
  vec2 r2 = vec2(12.5, 12.5) / uFboRes;
  vec3 bloom1 = (
    sampleSmooth(uv + vec2(-r1.x, 0.0)) + sampleSmooth(uv + vec2(r1.x, 0.0)) +
    sampleSmooth(uv + vec2(0.0, -r1.y)) + sampleSmooth(uv + vec2(0.0, r1.y))
  ) * 0.25;
  vec3 bloom2 = (
    sampleSmooth(uv + vec2(-r2.x, -r2.y)) + sampleSmooth(uv + vec2(r2.x, -r2.y)) +
    sampleSmooth(uv + vec2(-r2.x,  r2.y)) + sampleSmooth(uv + vec2(r2.x,  r2.y))
  ) * 0.25;
  vec3 glow = max(vec3(0.0), bloom1 - vec3(0.42)) * 0.68 + max(vec3(0.0), bloom2 - vec3(0.38)) * 0.55;
  col += glow * uBloomGain;

  vec2 vn = uv - 0.5;
  float vig = 1.0 - dot(vn, vn) * (0.48 + 0.24 * uCrtAmt);
  col *= clamp(vig, 0.46, 1.0);
  if(uCrtAmt > 0.05){
    float grain = (hash(pixCoord + floor(uTime * 16.0)) - 0.5) * 0.034 * uCrtAmt;
    col += grain;
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
