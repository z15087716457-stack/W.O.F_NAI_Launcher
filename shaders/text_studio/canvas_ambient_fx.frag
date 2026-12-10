#version 460 core
#include <flutter/runtime_effect.glsl>

// Single-pass 32-bit float ambient & pulse canvas FX shader for Text Studio (#12):
// - uMode = 0.0: mist (organic domain-warped fBM + fused Gaussian plumes)
// - uMode = 1.0: vignette / heartbeat pulse (C2 elliptical edge vignette)
// - uMode = 2.0: embers underglow (soft warm bottom atmospheric haze)
// - uMode = 3.0: flash pulse (C2 radial lightning bloom, white core -> ice blue)
// All modes finish with screen-space TPDF interleaved-gradient dithering
// to eliminate 8-bit concentric color banding on dark displays.
uniform vec2 uRes;
uniform float uPhase;
uniform vec3 uTone;
uniform float uAlpha;
uniform float uMode;
uniform float uDark;

out vec4 fragColor;

const float kTwoPi = 6.28318530718;

// Interleaved Gradient Noise (Jorge Jimenez) -> TPDF in [-1, 1]
float ign(vec2 p) {
  vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
  return fract(magic.z * fract(dot(p, magic.xy)));
}

float tpdf(vec2 p) {
  return ign(p) - ign(p + vec2(37.0, 17.0));
}

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

// Quintic value noise (C2 continuous, zero grid creases)
float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
  float v = 0.0;
  float amp = 0.52;
  mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
  for (int i = 0; i < 3; i++) {
    v += amp * vnoise(p);
    p = rot * p * 2.03 + vec2(11.3, 5.7);
    amp *= 0.50;
  }
  return v;
}

void main() {
  vec2 fc = FlutterFragCoord().xy;
  vec2 res = max(uRes, vec2(1.0));
  vec2 uv = fc / res;
  float aspect = res.x / res.y;
  float ang = uPhase * kTwoPi;

  float a = 0.0;
  vec3 rgb = uTone;

  if (uMode < 0.5) {
    // Mode 0: Unified organic drifting mist (fused floating-point density field)
    // Seamless 24s periodic drift using circular phase paths
    vec2 driftA = vec2(cos(ang) * 0.34, sin(ang) * 0.20);
    vec2 driftB = vec2(-sin(ang) * 0.26, cos(ang) * 0.16);
    vec2 pNoise = vec2((uv.x - 0.5) * min(aspect, 1.85), uv.y);

    // Gentle low-frequency domain warp breaks circular geometry into flowing mist
    float warpX = fbm(pNoise * 1.55 + driftA) - 0.5;
    float warpY = fbm(pNoise * 1.55 + vec2(4.7, -3.1) + driftB) - 0.5;
    vec2 wuv = uv + vec2(warpX, warpY) * vec2(0.11, 0.085);

    // Three wide, horizontally elongated, heavily overlapping Gaussian plumes
    vec2 c0 = vec2(0.24 + sin(ang) * 0.12, 0.88 + cos(ang) * 0.035);
    vec2 c1 = vec2(0.52 + sin(ang * 2.0 + 2.0) * 0.11, 0.76 + cos(ang + 1.0) * 0.04);
    vec2 c2 = vec2(0.80 + sin(ang + 4.0) * 0.12, 0.66 + cos(ang + 2.0) * 0.035);

    vec2 d0 = (wuv - c0) * vec2(1.16, 1.52);
    vec2 d1 = (wuv - c1) * vec2(1.04, 1.46);
    vec2 d2 = (wuv - c2) * vec2(1.14, 1.50);

    float g0 = exp(-dot(d0, d0) * 2.25);
    float g1 = exp(-dot(d1, d1) * 2.05);
    float g2 = exp(-dot(d2, d2) * 2.20);

    // Soft atmospheric base bed fusing the plumes into one cohesive bottom-rising haze
    float bed = smoothstep(0.08, 0.98, wuv.y) * 0.42;

    // Subtle organic billow modulation (keeps prose readability calm & restrained)
    float billow = fbm(pNoise * 2.40 + vec2(warpX, warpY) * 0.60 - driftB * 0.85);
    float texMod = 0.84 + 0.30 * billow;

    float rawField = (g0 * 0.72 + g1 * 0.78 + g2 * 0.66 + bed) * texMod;
    float mistDensity = 1.0 - exp(-rawField * 1.05);

    // Keep upper title/header area clean
    mistDensity *= smoothstep(0.0, 0.24, uv.y + 0.04);

    float maxCap = mix(0.28, 0.36, uDark);
    a = clamp(mistDensity * uAlpha * 1.42, 0.0, maxCap);
  } else if (uMode < 1.5) {
    // Mode 1: Smooth elliptical edge vignette / heartbeat pulse (zero Mach band / zero 8-bit rings)
    vec2 p = (uv - vec2(0.5, 0.49)) * 2.0;
    float dist = length(p);
    float edge = smoothstep(0.46, 1.38, dist);
    edge = edge * edge * (3.0 - 2.0 * edge);
    a = clamp(edge * uAlpha, 0.0, 0.55);
  } else if (uMode < 2.5) {
    // Mode 2: Soft embers bottom underglow with subtle convective warmth
    float rise = smoothstep(0.44, 1.0, uv.y);
    float shimmer = 0.88 + 0.12 * fbm(
      vec2(uv.x * 2.6, uv.y * 1.8) + vec2(cos(ang) * 0.25, sin(ang) * 0.25)
    );
    float curve = rise * rise * shimmer;
    a = clamp(curve * uAlpha * 1.15, 0.0, 0.28);
  } else {
    // Mode 3: Full-screen radial lightning flash pulse (white core -> #D2E6FF halo)
    float maxDim = max(res.x, res.y);
    vec2 d = (fc - vec2(res.x * 0.5, res.y * 0.35)) / max(maxDim * 0.72, 1.0);
    float r = clamp(length(d), 0.0, 1.0);
    float falloff = 1.0 - smoothstep(0.0, 1.0, r);
    falloff = falloff * falloff * (1.85 - 0.85 * falloff);
    a = clamp(falloff * uAlpha, 0.0, 0.75);
    rgb = mix(vec3(0.824, 0.902, 1.0), uTone, smoothstep(0.58, 0.0, r));
  }

  // Premultiplied output with dual-channel TPDF dithering (~1 LSB):
  // - Dithering aOut breaks quantization for bright/saturated tones;
  // - Dithering premul inside [0, aOut] breaks quantization for muted/dark-gray tones;
  // - Zero noise in fully transparent regions (mask -> 0).
  float mask = smoothstep(0.0, 0.012, a);
  float dA = tpdf(fc);
  float dC = tpdf(fc + vec2(17.3, 41.7));
  float aOut = clamp(a + dA * (1.25 / 255.0) * mask, 0.0, 1.0);
  vec3 premul = clamp(
    rgb * aOut + vec3(dC * (1.15 / 255.0) * mask),
    vec3(0.0),
    vec3(aOut)
  );
  fragColor = vec4(premul, aOut);
}
