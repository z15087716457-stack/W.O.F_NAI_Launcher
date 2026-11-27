#version 460 core
#include <flutter/runtime_effect.glsl>

uniform sampler2D uScene;
uniform vec2 uRes;
uniform vec2 uFboRes;
uniform float uEnergy;
out vec4 fragColor;

vec3 sampleBloom(vec2 uv) {
  vec2 texel = 1.0 / uFboRes;
  vec3 acc = vec3(0.0);
  float th = 0.75;
  float r1 = 2.4;
  float r2 = 5.4;
  float r3 = 9.5;
  vec3 c;
  c = texture(uScene, clamp(uv + vec2( r1,  0.0) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 1.00;
  c = texture(uScene, clamp(uv + vec2(-r1,  0.0) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 1.00;
  c = texture(uScene, clamp(uv + vec2( 0.0,  r1) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 1.00;
  c = texture(uScene, clamp(uv + vec2( 0.0, -r1) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 1.00;
  c = texture(uScene, clamp(uv + vec2( r2,  r2) * texel, 0.001, 0.999)).rgb;  acc += max(c - th, 0.0) * 0.72;
  c = texture(uScene, clamp(uv + vec2(-r2,  r2) * texel, 0.001, 0.999)).rgb;  acc += max(c - th, 0.0) * 0.72;
  c = texture(uScene, clamp(uv + vec2( r2, -r2) * texel, 0.001, 0.999)).rgb;  acc += max(c - th, 0.0) * 0.72;
  c = texture(uScene, clamp(uv + vec2(-r2, -r2) * texel, 0.001, 0.999)).rgb;  acc += max(c - th, 0.0) * 0.72;
  c = texture(uScene, clamp(uv + vec2( r3,  0.0) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 0.36;
  c = texture(uScene, clamp(uv + vec2(-r3,  0.0) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 0.36;
  c = texture(uScene, clamp(uv + vec2( 0.0,  r3) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 0.36;
  c = texture(uScene, clamp(uv + vec2( 0.0, -r3) * texel, 0.001, 0.999)).rgb; acc += max(c - th, 0.0) * 0.36;
  return acc * 0.125;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uRes;
  vec3 col = texture(uScene, clamp(uv, 0.001, 0.999)).rgb;
  vec3 bloom = sampleBloom(uv);
  float bloomGain = 0.36 + 0.16 * uEnergy;
  col += bloom * vec3(0.94, 0.97, 1.05) * bloomGain;
  float luma = dot(col, vec3(0.299, 0.587, 0.114));
  if (luma > 0.90) {
    float targetL = 0.90 + (luma - 0.90) / (1.0 + (luma - 0.90) * 1.4);
    col *= targetL / max(luma, 1e-4);
  }
  vec2 v = uv - 0.5;
  col *= (1.0 - dot(v, v) * 0.11);
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
