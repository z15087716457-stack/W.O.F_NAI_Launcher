#version 460 core
#include <flutter/runtime_effect.glsl>

uniform sampler2D uScene;
uniform vec2 uRes;
uniform vec2 uFboRes;
uniform float uDitherAmt;
uniform float uColorSteps;
uniform float uCrtAmt;
uniform float uEnergy;

out vec4 fragColor;

float bayer2(vec2 a) {
  vec2 m = mod(floor(a), 2.0);
  return fract(m.x * 0.5 + m.y * m.y * 0.75);
}
float bayer4(vec2 p) {
  vec2 m = mod(floor(p), 4.0);
  return bayer2(floor(m * 0.5)) * 0.25 + bayer2(m) + (0.5 / 16.0);
}

vec3 samplePix(vec2 pCoord) {
  vec2 uv = (pCoord + 0.5) / uFboRes;
  return texture(uScene, clamp(uv, vec2(0.001), vec2(0.999))).rgb;
}

vec3 sampleSmooth(vec2 uv) {
  return texture(uScene, clamp(uv, vec2(0.001), vec2(0.999))).rgb;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uRes;
  vec2 pixCoord = floor(uv * uFboRes);
  vec2 pixLocal = fract(uv * uFboRes);

  // Crisp nearest-snapped pixel art color
  vec3 raw = samplePix(pixCoord);

  // Subtle contrast & saturation lift before palette quantization (vivid rust gold vs cobalt vs turquoise!)
  float luma0 = dot(raw, vec3(0.2126, 0.7152, 0.0722));
  raw = mix(vec3(luma0), raw, 1.12);
  raw = clamp(raw, 0.0, 1.0);

  // Ordered Bayer 4x4 Hi-Bit Pixel Dithering (clean 15-bit / 32-bit artisanal palette feel!)
  float b = bayer4(pixCoord) - 0.5;
  vec3 quant = floor(raw * uColorSteps + b * uDitherAmt + 0.5) / uColorSteps;
  vec3 col = mix(raw, clamp(quant, 0.0, 1.0), clamp(uDitherAmt, 0.0, 1.0));

  // Delicate PVM pixel-cell definition (super clean, never muddy!)
  if (uCrtAmt > 0.02) {
    float gridY = 1.0 - uCrtAmt * 0.068 * smoothstep(0.72, 1.0, abs(pixLocal.y - 0.5) * 2.0);
    float gridX = 1.0 - uCrtAmt * 0.030 * smoothstep(0.78, 1.0, abs(pixLocal.x - 0.5) * 2.0);
    col *= gridY * gridX;
  }

  // Native-Resolution Selective Optical Bloom (ethereal glow over crisp pixels!)
  vec2 r1 = vec2(4.2, 4.2) / uFboRes;
  vec2 r2 = vec2(10.0, 10.0) / uFboRes;
  vec3 b1 = (
    sampleSmooth(uv + vec2(-r1.x, 0.0)) + sampleSmooth(uv + vec2(r1.x, 0.0)) +
    sampleSmooth(uv + vec2(0.0, -r1.y)) + sampleSmooth(uv + vec2(0.0, r1.y))
  ) * 0.25;
  vec3 b2 = (
    sampleSmooth(uv + vec2(-r2.x, -r2.y)) + sampleSmooth(uv + vec2(r2.x, -r2.y)) +
    sampleSmooth(uv + vec2(-r2.x,  r2.y)) + sampleSmooth(uv + vec2(r2.x,  r2.y))
  ) * 0.25;

  float th = 0.70;
  vec3 glow = max(vec3(0.0), b1 - th) * 0.44 + max(vec3(0.0), b2 - (th + 0.04)) * 0.34;
  col += glow * (0.95 + uEnergy * 0.22);

  // Hue-preserving highlight rolloff so sunlit cyan water & white megawall stay pure
  float l2 = dot(col, vec3(0.2126, 0.7152, 0.0722));
  if (l2 > 0.90) {
    float tL = 0.90 + (l2 - 0.90) / (1.0 + (l2 - 0.90) * 1.65);
    col *= (tL / max(l2, 1e-4));
  }

  vec2 vn = uv - 0.5;
  col *= clamp(1.0 - dot(vn, vn) * 0.28, 0.76, 1.0);

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
