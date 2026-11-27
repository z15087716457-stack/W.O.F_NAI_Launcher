#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform float uFlow;
uniform vec2 uMouse;    // -1..1 smooth pointer (y: -1 top, +1 bottom)
uniform float uRoam;    // 1 = default aerial slow cruise, 0 = hover gimbal
uniform float uEnergy;  // damped click energy
uniform vec4 uW0;       // click wave 0: (ndcX, ndcY, age01, env)
uniform vec4 uW1;
uniform vec4 uW2;

out vec4 fragColor;

const float PI = 3.14159265359;
const float CELL = 1.60;
const float H_CEIL = 17.5;

// Crisp high sunlight from upper-right casting long deep Prussian-cobalt shadows
const vec3 SUN_DIR = normalize(vec3(0.58, 0.70, -0.42));

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  vec4 v = vec4(i.x, i.x + 1.0, i.x, i.x + 1.0) * 127.1
         + vec4(i.y, i.y, i.y + 1.0, i.y + 1.0) * 311.7;
  vec4 h = fract(sin(v) * 43758.5453);
  vec2 m = mix(h.xz, h.yw, f.x);
  return mix(m.x, m.y, f.y);
}

float fbm2(vec2 p) {
  float s = 0.0;
  float a = 0.65;
  mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
  for (int i = 0; i < 2; i++) {
    if (uRes.x < 0.0) break;
    s += a * vnoise(p);
    p = m * p * 2.03 + vec2(9.7, 5.3);
    a = 0.35;
  }
  return s;
}

float fbm(vec2 p) {
  float s = 0.0;
  float a = 0.56;
  mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
  for (int i = 0; i < 3; i++) {
    if (uRes.x < 0.0) break;
    s += a * vnoise(p);
    p = m * p * 2.03 + vec2(9.7, 5.3);
    a *= 0.48;
  }
  return s;
}

// =========================================================================
// WORLD ZONING & LANDMARK GEOMETRY
// =========================================================================
float canalCenter(float z) {
  return sin(z * 0.09 + 0.3) * 0.62 - smoothstep(15.0, 26.0, z) * 1.15;
}

float canalHalfWidth(float z) {
  return 3.35 + 0.48 * sin(z * 0.21 + 0.7) + 0.28 * cos(z * 0.43) + smoothstep(15.5, 25.0, z) * 1.65;
}

// Monumental Top-Right Angled White Ribbed Brutalist Sloped Megastructure Wall
float megaWallHeight(vec2 xz, out float ribTop, out float tierBand, out vec3 estN) {
  float d = 0.58 * xz.x + 0.45 * xz.y - 14.2;
  float u = -0.45 * xz.x + 0.58 * xz.y;

  float ribP = fract(u * 0.48);
  float rib = smoothstep(0.10, 0.22, ribP) * smoothstep(0.90, 0.78, ribP);
  float subFin = smoothstep(0.43, 0.48, ribP) * smoothstep(0.57, 0.52, ribP) * 0.22;

  float tP = fract(d * 0.28);
  float stepLip = smoothstep(0.0, 0.09, tP) * smoothstep(1.0, 0.88, tP);

  float footRamp = smoothstep(0.0, 1.5, d);
  ribTop = clamp((rib + subFin) * footRamp, 0.0, 1.0);
  tierBand = stepLip;

  // Analytical surface normal from ramp slope + rib bevel (zero finite-difference calls!)
  float ribSlope = (smoothstep(0.10, 0.22, ribP) - smoothstep(0.78, 0.90, ribP)) * 1.15;
  float dhdd = 1.18;
  float dhdu = (ribP < 0.5 ? ribSlope : -ribSlope) * footRamp;
  float hx = dhdd * 0.58 - dhdu * 0.45;
  float hz = dhdd * 0.45 + dhdu * 0.58;
  estN = normalize(vec3(-hx, 1.0, -hz));

  if (d <= 0.0) return -1.0;
  return max(0.0, d * 1.18 + (rib * 0.92 + subFin * 0.28) * footRamp - (1.0 - stepLip) * 0.26 * footRamp);
}

// Wild, Sprawling, Deep Pine-Emerald Overgrown Forest Canopy (bold crowns for pixel clarity!)
float foliageHeight(vec2 xz, out float crownLit, out vec3 estN) {
  float cx = canalCenter(xz.y);
  float cw = canalHalfWidth(xz.y);
  float dx = xz.x - cx;
  float adx = abs(dx);

  crownLit = 0.0;
  estN = vec3(0.0, 1.0, 0.0);
  if (0.58 * xz.x + 0.45 * xz.y - 13.6 > 0.0 || xz.y > 21.5) return -1.0;
  if (abs(xz.y - 11.4) < 1.20 && adx < cw + 1.2) return -1.0;

  vec2 wOff = vec2(vnoise(xz * 0.22 + vec2(2.1, 5.4)) - 0.5, vnoise(xz * 0.22 + vec2(8.3, 1.7)) - 0.5) * 3.8;
  vec2 wxz = xz + wOff;
  float wdx = wxz.x - canalCenter(wxz.y);
  float wcw = canalHalfWidth(wxz.y);

  float leftWood = smoothstep(wcw - 0.8, wcw + 0.6, -wdx) * smoothstep(12.2, 7.2, -wdx)
                 * smoothstep(-6.5, 0.5, wxz.y) * smoothstep(16.8, 10.5, wxz.y);
  float rightWood = smoothstep(wcw - 0.7, wcw + 0.6, wdx) * smoothstep(11.6, 5.8, wdx)
                  * smoothstep(-13.5, -6.5, wxz.y) * smoothstep(6.2, 0.2, wxz.y);
  float upperLeft = smoothstep(wcw - 0.5, wcw + 0.8, -wdx) * smoothstep(10.5, 5.5, -wdx)
                  * smoothstep(13.0, 16.5, wxz.y) * smoothstep(22.0, 18.0, wxz.y) * 0.82;
  float wildPockets = smoothstep(0.50, 0.78, fbm2(xz * 0.18 + vec2(6.4, 3.2)))
                    * smoothstep(wcw - 0.3, wcw + 1.1, abs(wdx)) * smoothstep(19.0, 11.0, abs(wdx))
                    * smoothstep(19.5, 13.0, xz.y);

  float canalKeep = smoothstep(cw - 1.1, cw - 0.1, adx);
  float siloClearA = 1.0 - smoothstep(3.4, 2.0, length(xz - vec2(-11.2, -0.2)));
  float siloClearB = 1.0 - smoothstep(3.2, 1.8, length(xz - vec2(10.2, -0.8)));
  float siloClearC = 1.0 - smoothstep(3.0, 1.7, length(xz - vec2(6.4, -10.2)));

  float mask = clamp(max(max(leftWood * 1.18, rightWood * 1.18), max(upperLeft, wildPockets * 0.85)), 0.0, 1.0);
  mask *= canalKeep * siloClearA * siloClearB * siloClearC;

  float clN = fbm2(xz * 0.38 + vec2(1.4, 6.2));
  mask *= smoothstep(0.22, 0.56, clN + mask * 0.36);
  if (mask < 0.09) return -1.0;

  // Sculpted painterly multi-crown domes (single 3x3 Voronoi pass computes height + analytical dome normal!)
  vec2 g = xz * 0.84;
  vec2 gi = floor(g);
  vec2 gf = fract(g);
  float minD = 9.0;
  float bestH = 0.0;
  vec2 bestOff = vec2(0.0);
  for (int vk = 0; vk < 9; vk++) {
    if (uRes.x < 0.0) break;
    float fvk = float(vk);
    float oy = floor(fvk / 3.0) - 1.0;
    float ox = fvk - (oy + 1.0) * 3.0 - 1.0;
    vec2 cell = gi + vec2(ox, oy);
    vec2 j = hash22(cell + 17.3);
    vec2 diff = vec2(ox, oy) + (0.14 + 0.72 * j) - gf;
    float d2 = dot(diff, diff);
    if (d2 < minD) {
      minD = d2;
      bestOff = diff;
      bestH = 0.70 + 0.65 * hash12(cell * 2.1 + 4.7);
    }
  }
  float dome = sqrt(max(0.0, 0.58 - minD));
  float leafCluster = fbm2(xz * 3.4) * 0.44 + vnoise(xz * 7.5) * 0.14;
  float h = (0.36 + dome * 1.52 * bestH + leafCluster) * smoothstep(0.09, 0.44, mask);

  estN = normalize(vec3(-bestOff.x * 1.35, 0.60, -bestOff.y * 1.35));
  crownLit = clamp(dot(estN, SUN_DIR) * 0.5 + 0.5, 0.0, 1.0);
  return h;
}

// =========================================================================
// MONUMENTAL FUSED SUPERBLOCK ARCHITECTURE GENERATOR
// =========================================================================
void getCellGeom(
  vec2 cid,
  out vec3 bMin, out vec3 bMax,
  out vec3 cMin, out vec3 cMax,
  out float bType, out float bSeed, out vec2 bZoneInfo
) {
  bMin = vec3(0.0); bMax = vec3(0.0);
  cMin = vec3(0.0); cMax = vec3(0.0);
  bType = 0.0;
  bSeed = hash12(cid + 41.3);
  bZoneInfo = vec2(0.0);

  vec2 wc = (cid + 0.5) * CELL;
  float cx = canalCenter(wc.y);
  float cw = canalHalfWidth(wc.y);
  float dx = wc.x - cx;
  float adx = abs(dx);

  if (0.58 * wc.x + 0.45 * wc.y - 14.2 > -0.30) return;

  // 1) Far Top-Left Ruined Upper-Tier Dam Spillway & Stepped Megablocks
  if (wc.y > 22.8) {
    if (abs(wc.x + 2.2) < 4.6 && wc.y < 26.8) {
      if (bSeed > 0.62) {
        bMin = vec3(0.14, 0.0, 0.14);
        bMax = vec3(0.86, 1.6 + 2.4 * bSeed, 0.86);
        bType = 6.0;
      }
      return;
    }
    vec2 upId = floor((cid + 100.0) / 2.0);
    float uH = hash12(upId + 17.9);
    vec2 uSub = mod(cid + 100.0, 2.0);
    float pL = (uSub.x < 0.5) ? 0.06 : 0.0;
    float pR = (uSub.x > 0.5) ? 0.94 : 1.0;
    float pB = (uSub.y < 0.5) ? 0.06 : 0.0;
    float pT = (uSub.y > 0.5) ? 0.94 : 1.0;
    float cliffH = 3.4 + 4.8 * uH + smoothstep(23.0, 32.0, wc.y) * 2.4;
    bMin = vec3(pL, 0.0, pB);
    bMax = vec3(pR, cliffH, pT);
    bType = (uH > 0.55) ? 1.0 : 6.0;
    bZoneInfo = vec2(uH, 1.0);
    return;
  }

  // 2) Slender Weathered Steel Truss Bridge spanning the flooded canal
  if (abs(cid.y - 7.0) < 0.5 && adx < cw + 1.9) {
    bMin = vec3(0.0, 1.48, 0.28);
    bMax = vec3(1.0, 1.88, 0.72);
    if (mod(cid.x + 20.0, 2.0) < 0.5 && adx > 0.9) {
      cMin = vec3(0.35, 0.0, 0.32);
      cMax = vec3(0.65, 1.49, 0.68);
    }
    bType = 4.0;
    return;
  }

  // Central flooded canal: crisp open water
  if (adx < cw - 0.15) return;

  // 3) HERO LANDMARK 1: Monumental Ruined Skeletal Skyscraper Monolith
  if (cid.x >= 4.0 && cid.x <= 7.0 && cid.y >= 3.0 && cid.y <= 6.0) {
    if (cid.x >= 5.0 && cid.x <= 6.0 && cid.y >= 4.0 && cid.y <= 5.0) {
      float crumble = (cid.x == 5.0 && cid.y == 4.0) ? 10.65 :
                      (cid.x == 6.0 && cid.y == 4.0) ? 10.25 :
                      (cid.x == 5.0 && cid.y == 5.0) ? 10.05 : 9.65;
      float pL = (cid.x == 5.0) ? 0.06 : 0.0;
      float pR = (cid.x == 6.0) ? 0.94 : 1.0;
      float pB = (cid.y == 4.0) ? 0.06 : 0.0;
      float pT = (cid.y == 5.0) ? 0.94 : 1.0;
      bMin = vec3(pL, 0.0, pB);
      bMax = vec3(pR, crumble, pT);
      if (cid.x == 5.0 && cid.y == 4.0) {
        cMin = vec3(0.06, crumble, 0.06);
        cMax = vec3(0.92, crumble + 0.85, 0.32);
      } else if (cid.x == 6.0 && cid.y == 5.0) {
        cMin = vec3(0.64, crumble, 0.22);
        cMax = vec3(0.94, crumble + 0.72, 0.94);
      } else if (cid.x == 6.0 && cid.y == 4.0) {
        cMin = vec3(0.56, crumble, 0.06);
        cMax = vec3(0.94, crumble + 0.45, 0.46);
      }
      bType = 3.0;
      bZoneInfo = vec2(0.88, 1.0);
      return;
    }
    if (cid.x == 4.0 && cid.y == 3.0) return;
    float podH = (cid.y == 6.0) ? 3.55 : (cid.x == 4.0 ? 2.65 : 3.20);
    float pL = (cid.x == 4.0) ? 0.08 : 0.0;
    float pR = (cid.x == 7.0) ? 0.92 : 1.0;
    float pB = (cid.y == 3.0) ? 0.08 : 0.0;
    float pT = (cid.y == 6.0) ? 0.92 : 1.0;
    bMin = vec3(pL, 0.0, pB);
    bMax = vec3(pR, podH, pT);
    bType = 1.0;
    bZoneInfo = vec2(0.75, 1.0);
    return;
  }

  // 4) HERO LANDMARK 2: Upper-Right Fused Brutalist Citadel Complex
  if (cid.x >= 3.0 && cid.x <= 6.0 && cid.y >= 8.0 && cid.y <= 11.0) {
    if (cid.x == 4.0 && cid.y == 9.0) return;
    bool isNorthWing = (cid.y >= 10.0 && cid.x >= 4.0);
    bool isWestTower = (cid.x <= 4.0 && cid.y <= 9.0);
    float h = isNorthWing ? 5.25 : (isWestTower ? 4.55 : 3.25);
    float pL = (cid.x == 3.0) ? 0.06 : 0.0;
    float pR = (cid.x == 6.0) ? 0.94 : 1.0;
    float pB = (cid.y == 8.0) ? 0.06 : 0.0;
    float pT = (cid.y == 11.0) ? 0.94 : 1.0;
    bMin = vec3(pL, 0.0, pB);
    bMax = vec3(pR, h, pT);
    bType = 1.0;
    bZoneInfo = vec2(0.62, 1.0);
    return;
  }

  // Flooded sunlit plaza right in front of the giant white megawall
  if (cid.x >= 6.0 && cid.x <= 10.0 && cid.y >= 6.0 && cid.y <= 8.0) return;

  // 5) HERO LANDMARK 3: White Cylindrical Industrial Storage Silo Clusters
  bool siloA = (cid.x >= -8.0 && cid.x <= -6.0 && cid.y >= -1.0 && cid.y <= 0.0);
  bool siloB = (cid.x >= 5.0 && cid.x <= 7.0 && cid.y >= -1.0 && cid.y <= 0.0);
  bool siloC = (cid.x >= 3.0 && cid.x <= 5.0 && cid.y >= -7.0 && cid.y <= -6.0);
  bool siloD = (cid.x >= -11.0 && cid.x <= -10.0 && cid.y >= 4.0 && cid.y <= 5.0);

  if (siloA || siloB || siloC || siloD) {
    float rTank = 0.43;
    float hTank = 1.88 + 0.24 * hash12(cid + 2.9);
    bMin = vec3(0.50, 0.50, rTank);
    bMax = vec3(0.0, hTank, 0.0);
    bType = 2.0;
    return;
  }

  // 6) HERO LANDMARK 4: Left-Middle Concrete Factory + Long Pale Ribbed Hall
  if (cid.x >= -9.0 && cid.x <= -6.0 && cid.y >= 2.0 && cid.y <= 5.0) {
    if (cid.x == -6.0) {
      float pB = (cid.y == 2.0) ? 0.08 : 0.0;
      float pT = (cid.y == 5.0) ? 0.92 : 1.0;
      bMin = vec3(0.08, 0.0, pB);
      bMax = vec3(0.92, 2.38, pT);
      bType = 5.0;
      bZoneInfo = vec2(0.25, 1.0);
      return;
    }
    if (cid.y >= 3.0) {
      float pL = (cid.x == -9.0) ? 0.06 : 0.0;
      float pR = (cid.x == -7.0) ? 0.94 : 1.0;
      float pB = (cid.y == 3.0) ? 0.06 : 0.0;
      float pT = (cid.y == 5.0) ? 0.94 : 1.0;
      bMin = vec3(pL, 0.0, pB);
      bMax = vec3(pR, 2.95, pT);
      bType = 1.0;
      bZoneInfo = vec2(0.18, 1.0);
      return;
    }
    return;
  }

  // Reserve forest clearings along both riverbanks
  if (dx < 0.0 && adx < cw + 3.8 && wc.y > -4.5 && wc.y < 14.5) {
    if (adx < cw + 0.9 && bSeed > 0.80) {
      bMin = vec3(0.10, 0.0, 0.10);
      bMax = vec3(0.90, 0.55 + 0.45 * bSeed, 0.90);
      bType = 7.0;
    }
    return;
  }
  if (dx > 0.0 && adx < cw + 3.6 && wc.y > -10.5 && wc.y < 2.8) {
    if (adx < cw + 0.8 && bSeed > 0.84) {
      bMin = vec3(0.10, 0.0, 0.10);
      bMax = vec3(0.90, 0.50 + 0.40 * bSeed, 0.90);
      bType = 7.0;
    }
    return;
  }

  // 7) GENERAL MONUMENTAL FUSED SUPERBLOCKS
  vec2 sbId = floor((cid + 400.0) / 4.0);
  vec2 sbSub = mod(cid + 400.0, 4.0);
  float sbH = hash12(sbId + 19.3);
  float sbH2 = hash12(sbId * 1.9 + 73.1);

  if (sbSub.x > 2.5 || sbSub.y > 2.5) return;
  if (sbH > 0.52 && sbSub.x == 1.0 && sbSub.y == 1.0) return;
  if (sbH2 < 0.28 && sbSub.x == 2.0 && sbSub.y == 0.0) return;

  float pL = (sbSub.x < 0.5) ? 0.06 : 0.0;
  float pR = (sbSub.x > 1.5) ? 0.94 : 1.0;
  float pB = (sbSub.y < 0.5) ? 0.06 : 0.0;
  float pT = (sbSub.y > 1.5) ? 0.94 : 1.0;

  float wingStep = (sbSub.y > 1.5 && sbH2 > 0.48) ? 0.88 : 0.0;
  float baseH = mix(1.65, 3.55, sbH) + wingStep;
  float nearHero = smoothstep(10.0, 4.5, length(wc - vec2(9.2, 7.6)));
  baseH = mix(baseH, min(baseH, 2.55), nearHero);
  baseH += smoothstep(13.0, 22.0, wc.y) * 1.15 * sbH2;

  bMin = vec3(pL, 0.0, pB);
  bMax = vec3(pR, baseH, pT);

  if (sbSub.x == 1.0 && sbSub.y == 2.0 && sbH2 > 0.50) {
    cMin = vec3(0.08, baseH, 0.14);
    cMax = vec3(0.92, baseH + 0.55, 0.86);
  }
  bType = (sbH > 0.72) ? 5.0 : 1.0;
  bZoneInfo = vec2(sbH, (pL + (1.0 - pR) + pB + (1.0 - pT)) > 0.01 ? 1.0 : 0.0);
}

float hitBox(vec3 ro, vec3 rd, vec3 invRd, vec3 bMin, vec3 bMax, float tMin, float tMax, out vec3 outN) {
  vec3 t0 = (bMin - ro) * invRd;
  vec3 t1 = (bMax - ro) * invRd;
  vec3 tNear = min(t0, t1);
  vec3 tFar  = max(t0, t1);
  float tEnter = max(max(tNear.x, tNear.y), max(tNear.z, tMin));
  float tExit  = min(min(tFar.x, tFar.y), min(tFar.z, tMax));
  if (tEnter > tExit || tExit < tMin) return -1.0;

  if (tNear.y >= tNear.x && tNear.y >= tNear.z) {
    outN = vec3(0.0, rd.y < 0.0 ? 1.0 : -1.0, 0.0);
  } else if (tNear.x >= tNear.z) {
    outN = vec3(rd.x < 0.0 ? 1.0 : -1.0, 0.0, 0.0);
  } else {
    outN = vec3(0.0, 0.0, rd.z < 0.0 ? 1.0 : -1.0);
  }
  return tEnter;
}

float hitCylinder(vec3 ro, vec3 rd, vec2 center, float rad, float height, float tMin, float tMax, out vec3 outN) {
  float bestT = -1.0;
  vec3 bestN = vec3(0.0, 1.0, 0.0);

  if (abs(rd.y) > 1e-5) {
    float tCap = (height - ro.y) / rd.y;
    if (tCap >= tMin && tCap <= tMax) {
      vec2 pCap = ro.xz + rd.xz * tCap - center;
      if (dot(pCap, pCap) <= rad * rad) {
        bestT = tCap;
        bestN = vec3(0.0, 1.0, 0.0);
      }
    }
  }
  vec2 oc = ro.xz - center;
  float a = dot(rd.xz, rd.xz);
  if (a > 1e-6) {
    float b = dot(oc, rd.xz);
    float c = dot(oc, oc) - rad * rad;
    float disc = b * b - a * c;
    if (disc >= 0.0) {
      float sq = sqrt(disc);
      float tWall = (-b - sq) / a;
      if (tWall >= tMin && tWall <= tMax && (bestT < 0.0 || tWall < bestT)) {
        float yHit = ro.y + rd.y * tWall;
        if (yHit >= 0.0 && yHit <= height) {
          vec2 n2 = normalize(oc + rd.xz * tWall);
          bestT = tWall;
          bestN = vec3(n2.x, 0.0, n2.y);
        }
      }
    }
  }
  outN = bestN;
  return bestT;
}

// Single-call-site MegaWall raymarch + in-loop bisection (zero duplicate FXC AST!)
float traceMegaWall(vec3 ro, vec3 rd, float tMin, float tMax, out vec3 outN, out float outRib, out float outTier) {
  outN = vec3(0.0, 1.0, 0.0);
  outRib = 1.0;
  outTier = 1.0;

  float d0 = 0.58 * ro.x + 0.45 * ro.z - 14.0;
  float dd = 0.58 * rd.x + 0.45 * rd.z;
  float tEnter = tMin;
  float tExit = tMax;
  if (dd > 1e-4) {
    tEnter = max(tEnter, -d0 / dd);
  } else if (dd < -1e-4) {
    tExit = min(tExit, -d0 / dd);
  } else if (d0 < 0.0) {
    return -1.0;
  }
  if (tEnter >= tExit) return -1.0;

  float t = tEnter;
  float prevT = t;
  bool refining = false;
  float lo = tEnter;
  float hi = tEnter;
  int refSteps = 0;

  for (int i = 0; i < 44; i++) {
    float tEval = refining ? 0.5 * (lo + hi) : t;
    vec3 p = ro + rd * tEval;
    float r1, r2;
    vec3 eN;
    float h = megaWallHeight(p.xz, r1, r2, eN);
    float diff = p.y - h;
    if (refining) {
      if (h >= 0.0 && diff <= 0.0) {
        hi = tEval;
        outN = eN;
        outRib = r1;
        outTier = r2;
      } else {
        lo = tEval;
      }
      refSteps++;
      if (refSteps >= 5) return 0.5 * (lo + hi);
    } else {
      if (h >= 0.0 && diff <= 0.0) {
        refining = true;
        lo = prevT;
        hi = t;
        outN = eN;
        outRib = r1;
        outTier = r2;
        refSteps = 0;
      } else {
        prevT = t;
        t += clamp(diff * 0.44, 0.14, 0.92);
        if (t > tExit) break;
      }
    }
  }
  return refining ? 0.5 * (lo + hi) : -1.0;
}

// Single-call-site Foliage raymarch + in-loop bisection (eliminates 4 redundant inlined copies!)
float traceFoliage(vec3 ro, vec3 rd, float tMin, float tMax, out vec3 outN, out float outCrownLit) {
  outN = vec3(0.0, 1.0, 0.0);
  outCrownLit = 0.5;
  if (rd.y >= -1e-4) return -1.0;
  float tA = max(tMin, (2.75 - ro.y) / rd.y);
  float tB = min(tMax, (0.0 - ro.y) / rd.y);
  if (tA >= tB) return -1.0;

  float stepDt = (tB - tA) / 20.0;
  float t = tA;
  float prevT = t;
  bool refining = false;
  float lo = tA;
  float hi = tA;
  int refSteps = 0;

  for (int i = 0; i < 24; i++) {
    float tEval = refining ? 0.5 * (lo + hi) : t;
    vec3 p = ro + rd * tEval;
    float cl;
    vec3 eN;
    float h = foliageHeight(p.xz, cl, eN);
    if (refining) {
      if (h > 0.05 && p.y <= h) {
        hi = tEval;
        outN = eN;
        outCrownLit = cl;
      } else {
        lo = tEval;
      }
      refSteps++;
      if (refSteps >= 3) return 0.5 * (lo + hi);
    } else {
      if (h > 0.05 && p.y <= h) {
        refining = true;
        lo = prevT;
        hi = t;
        outN = eN;
        outCrownLit = cl;
        refSteps = 0;
      } else {
        prevT = t;
        t += stepDt;
        if (t > tB) break;
      }
    }
  }
  return refining ? 0.5 * (lo + hi) : -1.0;
}

float evalCloudLight(vec3 p, vec3 ro, vec3 fwd, vec3 right, vec3 up, float focal, float aspect, out float beamBoost) {
  vec2 cloudUV = (p.xz + SUN_DIR.xz * ((28.0 - p.y) / SUN_DIR.y)) * 0.036;
  vec2 wind = vec2(-0.020, 0.015) * uFlow;
  float c1 = fbm2(cloudUV + wind);
  float c2 = vnoise(cloudUV * 2.05 - wind * 1.3 + vec2(5.1, 2.3));
  float cloud = smoothstep(0.42, 0.76, c1 * 0.70 + c2 * 0.30);
  float sunLit = mix(1.0, 0.54, cloud);

  vec3 rel = p - ro;
  float df = max(0.5, dot(rel, fwd));
  vec2 sp = vec2(dot(rel, right), dot(rel, up)) * (focal / df);
  vec2 ndc = vec2(sp.x / aspect, sp.y) * 2.0;

  beamBoost = 0.0;
  for (int i = 0; i < 3; i++) {
    vec4 w = (i == 0) ? uW0 : (i == 1 ? uW1 : uW2);
    if (w.w > 0.002) {
      vec2 wPos = vec2(w.x, -w.y);
      vec2 d = (ndc - wPos) * vec2(aspect * 0.62, 1.0);
      float rad = 0.19 + w.z * 0.46;
      float spot = exp(-dot(d, d) / max(0.018, rad * rad * 0.46));
      float ring = exp(-pow((length(d) - rad * 0.86) * 8.5, 2.0)) * 0.46;
      beamBoost += (spot + ring) * w.w;
    }
  }
  beamBoost = clamp(beamBoost, 0.0, 1.40);
  return clamp(sunLit + beamBoost * 0.54, 0.0, 1.35);
}

// =========================================================================
// PIXEL-ART TUNED ARCHITECTURAL MATERIALITY (Bold readable rust/white/cobalt!)
// =========================================================================
vec3 shadeBuilding(
  vec3 p, vec3 n, float bType, vec2 cid, float bSeed, vec2 bZone,
  float sunVis, float cloudLit, float beamBoost
) {
  vec2 localXZ = fract(p.xz / CELL);
  float topFace = smoothstep(0.65, 0.92, n.y);
  float ndl = max(0.0, dot(n, SUN_DIR));

  float macroRust = fbm2(p.xz * 0.28 + vec2(3.1, 7.8));
  float medRust   = fbm2(p.xz * 0.82 + vec2(6.4, 2.2));
  float fineN     = vnoise(p.xz * 3.6 + p.y * 1.8);

  vec3 litCol;
  vec3 shdCol;

  if (bType == 2.0) {
    vec2 tc = localXZ - vec2(0.5);
    float rDist = length(tc);
    float rimRing = smoothstep(0.34, 0.42, rDist);
    float innerRing = smoothstep(0.024, 0.0, abs(rDist - 0.24)) * 0.24;
    float roofStain = smoothstep(0.56, 0.82, medRust + bSeed * 0.20);

    vec3 chalk = vec3(0.90, 0.95, 0.99) - fineN * 0.07;
    vec3 rust  = vec3(0.84, 0.56, 0.26);
    vec3 baseA = mix(chalk, rust, roofStain * 0.36);
    if (topFace > 0.5) {
      baseA *= (1.0 - rimRing * 0.34 - innerRing);
      baseA += vec3(0.08, 0.09, 0.10) * smoothstep(0.09, 0.04, rDist);
    } else {
      float band = smoothstep(0.08, 0.0, abs(fract(p.y * 1.45) - 0.5)) * 0.22;
      baseA *= (0.86 - band) * (0.66 + 0.34 * smoothstep(0.0, 1.7, p.y));
    }
    litCol = baseA * vec3(1.10, 1.06, 1.00);
    shdCol = baseA * vec3(0.16, 0.32, 0.54);

  } else if (bType == 3.0) {
    float flGrid  = smoothstep(0.16, 0.28, fract(p.y * 1.95));
    float colGrid = smoothstep(0.16, 0.28, fract((p.x + p.z) * 2.05));
    float winHole = flGrid * colGrid;
    float rustPatch = smoothstep(0.45, 0.78, medRust);

    if (topFace > 0.5) {
      vec3 roofBase = mix(vec3(0.48, 0.54, 0.60), vec3(0.90, 0.58, 0.24), rustPatch * 0.78);
      roofBase *= (0.76 + 0.28 * fineN);
      litCol = roofBase * vec3(1.14, 1.06, 0.94);
      shdCol = roofBase * vec3(0.14, 0.28, 0.48);
    } else {
      vec3 conc = mix(vec3(0.66, 0.75, 0.84), vec3(0.82, 0.54, 0.26), rustPatch * 0.38);
      vec3 wallBase = mix(conc, vec3(0.06, 0.14, 0.26), winHole * 0.80);
      float vertRib = smoothstep(0.09, 0.0, abs(fract((p.x - p.z) * 0.62) - 0.5)) * 0.30;
      wallBase += vec3(0.28, 0.36, 0.44) * vertRib;
      wallBase *= (0.68 + 0.36 * smoothstep(0.0, 9.8, p.y));
      litCol = wallBase * vec3(1.14, 1.08, 1.02);
      shdCol = wallBase * vec3(0.14, 0.32, 0.56);
    }

  } else if (bType == 4.0) {
    float edgeRail = smoothstep(0.16, 0.21, abs(localXZ.y - 0.5));
    float deckRust = vnoise(p.xz * 1.4);
    vec3 roadCol = mix(vec3(0.32, 0.40, 0.48), vec3(0.84, 0.54, 0.24), smoothstep(0.40, 0.78, deckRust) * 0.72);
    roadCol = mix(roadCol, vec3(0.10, 0.17, 0.26), edgeRail * 0.68);
    roadCol += vec3(0.20, 0.22, 0.22) * smoothstep(0.05, 0.015, abs(localXZ.y - 0.5));
    litCol = roadCol * vec3(1.14, 1.06, 0.96);
    shdCol = roadCol * vec3(0.16, 0.32, 0.54);

  } else if (bType == 5.0) {
    float rib = sin(p.x * 11.5) * 0.5 + 0.5;
    float roofRust = smoothstep(0.54, 0.82, medRust);
    vec3 paleRoof = vec3(0.88, 0.93, 0.97) - fineN * 0.06;
    vec3 rustGold = vec3(0.88, 0.58, 0.25);
    vec3 shedBase = mix(paleRoof, rustGold, roofRust * 0.56);
    if (topFace > 0.5) {
      shedBase *= (0.76 + 0.30 * rib);
      float joint = smoothstep(0.05, 0.0, abs(fract(p.z * 0.45) - 0.5)) * 0.24;
      shedBase *= (1.0 - joint);
    } else {
      shedBase *= 0.64;
    }
    litCol = shedBase * vec3(1.14, 1.09, 1.02);
    shdCol = shedBase * vec3(0.16, 0.32, 0.54);

  } else if (bType == 6.0) {
    float sluiceRib = smoothstep(0.18, 0.30, fract(p.x * 0.85));
    vec3 cliffBase = mix(vec3(0.44, 0.58, 0.70), vec3(0.84, 0.58, 0.32), smoothstep(0.40, 0.76, macroRust) * 0.54);
    if (topFace < 0.5) cliffBase *= (0.72 + 0.28 * sluiceRib);
    litCol = cliffBase * vec3(1.10, 1.06, 1.00);
    shdCol = cliffBase * vec3(0.22, 0.42, 0.66);

  } else if (bType == 7.0) {
    vec3 rub = mix(vec3(0.56, 0.64, 0.70), vec3(0.84, 0.56, 0.26), smoothstep(0.30, 0.70, medRust) * 0.68);
    litCol = rub * vec3(1.12, 1.06, 0.96);
    shdCol = rub * vec3(0.16, 0.32, 0.52);

  } else {
    if (topFace > 0.5) {
      float rustAmt = smoothstep(0.34, 0.72, macroRust * 0.62 + medRust * 0.38 + (bZone.x - 0.46) * 0.28);
      vec3 bleachedConc = vec3(0.86, 0.91, 0.96) - fineN * 0.12;
      vec3 darkRoof     = vec3(0.28, 0.35, 0.43);
      vec3 rustOchre    = vec3(0.94, 0.62, 0.25);

      vec2 slabG = fract(p.xz * 0.625);
      float slabSeam = (smoothstep(0.04, 0.0, min(slabG.x, 1.0 - slabG.x))
                      + smoothstep(0.04, 0.0, min(slabG.y, 1.0 - slabG.y))) * 0.20;

      vec3 roofBase = mix(bleachedConc, darkRoof, smoothstep(0.42, 0.72, vnoise(p.xz * 0.62 + 4.1)) * 0.52);
      roofBase = mix(roofBase, rustOchre, rustAmt * 0.80);
      roofBase *= (1.0 - clamp(slabSeam, 0.0, 0.26));

      vec2 hvG = fract(p.xz * 1.75);
      vec2 hvId = floor(p.xz * 1.75);
      float hasHv = step(0.62, hash12(hvId + vec2(11.3, 5.7)));
      float hvBox = step(0.22, hvG.x) * step(hvG.x, 0.76) * step(0.22, hvG.y) * step(hvG.y, 0.76);
      float hvShd = step(0.10, hvG.x) * step(hvG.x, 0.64) * step(0.28, hvG.y) * step(hvG.y, 0.84);
      roofBase *= (1.0 - hasHv * hvShd * (1.0 - hvBox) * 0.48);
      roofBase = mix(roofBase, vec3(0.94, 0.97, 1.00), hasHv * hvBox * 0.76);

      float moss = smoothstep(0.62, 0.84, medRust) * smoothstep(3.0, 1.4, p.y);
      roofBase = mix(roofBase, vec3(0.14, 0.31, 0.24), moss * 0.60);

      litCol = roofBase * vec3(1.14, 1.06, 0.96);
      shdCol = roofBase * vec3(0.14, 0.29, 0.52);
    } else {
      float horSlit = smoothstep(0.54, 0.64, fract(p.y * 1.38)) * smoothstep(0.92, 0.82, fract(p.y * 1.38));
      float pilaster = smoothstep(0.14, 0.24, fract((p.x + p.z) * 1.55));
      float streak = smoothstep(0.48, 0.80, vnoise(vec2((p.x + p.z) * 2.5, p.y * 0.30)));
      vec3 wallBase = mix(vec3(0.58, 0.67, 0.76), vec3(0.80, 0.52, 0.24), streak * 0.48);
      wallBase = mix(wallBase, vec3(0.06, 0.14, 0.26), horSlit * pilaster * 0.76);
      wallBase *= (0.85 + 0.15 * pilaster);
      wallBase *= mix(0.50, 1.0, smoothstep(0.0, 0.75, p.y));
      litCol = wallBase * vec3(1.10, 1.05, 0.98);
      shdCol = wallBase * vec3(0.14, 0.30, 0.54);
    }
  }

  float direct = ndl * sunVis * cloudLit;
  vec3 col = mix(shdCol, litCol, clamp(direct, 0.0, 1.0));
  col += litCol * vec3(0.46, 0.36, 0.22) * beamBoost * (0.28 + 0.72 * ndl * sunVis);
  return col;
}

vec3 shadeMegaWall(vec3 p, vec3 n, float ribTop, float tierBand, float sunVis, float cloudLit, float beamBoost) {
  float ndl = max(0.0, dot(n, SUN_DIR));
  float panelN = vnoise(p.xz * 2.2 + p.y * 0.8);
  float grime  = fbm2(p.xz * 0.50 + vec2(2.1, 6.4));

  vec3 chalkWhite  = vec3(0.98, 1.00, 1.04) - panelN * 0.04;
  vec3 grooveSlate = vec3(0.20, 0.38, 0.60);
  vec3 baseA = mix(grooveSlate, chalkWhite, ribTop);
  baseA *= mix(0.66, 1.0, tierBand);
  baseA = mix(baseA, vec3(0.78, 0.58, 0.36), smoothstep(2.4, 0.2, p.y) * grime * 0.36);

  vec3 litCol = baseA * vec3(1.24, 1.20, 1.15);
  vec3 shdCol = baseA * vec3(0.18, 0.36, 0.62);
  float direct = clamp((0.22 + 0.95 * ndl) * sunVis * cloudLit, 0.0, 1.0);
  vec3 col = mix(shdCol, litCol, direct);
  col += vec3(0.36, 0.34, 0.30) * ribTop * beamBoost * 0.42;
  return col;
}

vec3 shadeFoliage(vec3 p, vec3 n, float crownLit, float sunVis, float cloudLit, float beamBoost) {
  float ndl = max(0.0, dot(n, SUN_DIR));
  float leafVar   = vnoise(p.xz * 2.4 + vec2(4.2, 1.9));
  float microLeaf = vnoise(p.xz * 8.5);

  vec3 abyssPine  = vec3(0.04, 0.12, 0.17);
  vec3 deepSpruce = vec3(0.11, 0.27, 0.24);
  vec3 sunSage    = vec3(0.39, 0.54, 0.38) + vec3(0.06, 0.05, -0.02) * leafVar;

  float litMix = clamp((ndl * 0.65 + crownLit * 0.45) * sunVis * cloudLit, 0.0, 1.0);
  float dapple = (microLeaf - 0.5) * 0.28;
  vec3 col = mix(abyssPine, deepSpruce, smoothstep(0.05, 0.50, litMix + dapple));
  col = mix(col, sunSage, smoothstep(0.46, 0.90, litMix + dapple * 0.8));

  col *= (0.80 + 0.24 * microLeaf);
  col += vec3(0.20, 0.30, 0.18) * beamBoost * (0.28 + 0.72 * sunVis);
  return col;
}

vec3 shadeWater(vec3 p, vec3 rd, float sunVis, float cloudLit, float beamBoost) {
  float cx = canalCenter(p.z);
  float cw = canalHalfWidth(p.z);
  float distFromCenter = abs(p.x - cx);
  float bankProx = smoothstep(cw - 1.5, cw + 0.1, distFromCenter);

  vec2 flow1 = p.xz * vec2(2.00, 1.40) + vec2(0.0, uFlow * 0.85);
  vec2 flow2 = p.xz * vec2(4.80, 3.40) + vec2(uFlow * 0.20, uFlow * 1.45);
  float w1 = fbm(flow1);
  float w2 = vnoise(flow2);

  float eps = 0.07;
  float wx = (vnoise(flow1 + vec2(eps, 0.0)) - vnoise(flow1)) * 0.72 + (vnoise(flow2 + vec2(eps, 0.0)) - w2) * 0.52;
  float wz = (vnoise(flow1 + vec2(0.0, eps)) - vnoise(flow1)) * 0.72 + (vnoise(flow2 + vec2(0.0, eps)) - w2) * 0.52;
  vec3 nw = normalize(vec3(-wx * 1.50, 1.0, -wz * 1.50));

  float subRoad = smoothstep(0.07, 0.02, abs(fract(p.x * 0.62) - 0.5)) * 0.22
                + smoothstep(0.06, 0.02, abs(fract(p.z * 0.34) - 0.5)) * 0.16;
  float sunkenMedian = exp(-pow((p.x - cx + 0.35 * sin(p.z * 0.25)) * 1.60, 2.0))
                     * smoothstep(0.46, 0.76, fbm2(p.xz * 0.72 + vec2(3.3, 1.9)));
  float rustBar = smoothstep(0.64, 0.86, fbm2(p.xz * 1.02 + vec2(7.1, 3.2))) * (0.48 + 0.52 * bankProx);

  vec3 waterDeep   = vec3(0.05, 0.25, 0.48);
  vec3 waterMid    = vec3(0.13, 0.60, 0.88);
  vec3 waterBright = vec3(0.50, 0.90, 1.00);

  float midGlow = clamp(1.0 - bankProx * 0.62 + (w1 - 0.5) * 0.32, 0.0, 1.0);
  vec3 baseWater = mix(waterDeep, waterMid, midGlow);
  baseWater = mix(baseWater, waterBright, smoothstep(0.42, 0.82, w1 * 0.55 + w2 * 0.45) * 0.56);

  baseWater = mix(baseWater, vec3(0.09, 0.24, 0.40), subRoad * 0.70);
  baseWater = mix(baseWater, vec3(0.76, 0.54, 0.26), max(rustBar * 0.76, sunkenMedian * 0.56));

  float bridgeWake = exp(-pow((p.z - 10.6) * 0.75, 2.0)) * smoothstep(0.44, 0.74, w1 * 0.6 + w2 * 0.4) * (1.0 - bankProx * 0.4);
  float fallFoam   = smoothstep(15.0, 23.0, p.z) * smoothstep(0.30, 0.72, w1 * 0.65 + w2 * 0.35);
  float shoreFoam  = bankProx * smoothstep(0.55, 0.82, w2);
  float medianFoam = sunkenMedian * smoothstep(0.46, 0.76, w2);
  float foam = clamp(fallFoam * 0.88 + bridgeWake * 0.52 + shoreFoam * 0.44 + medianFoam * 0.52, 0.0, 0.95);

  vec3 viewDir = -rd;
  float fresnel = pow(1.0 - max(0.0, dot(viewDir, nw)), 3.0);
  vec3 halfV = normalize(SUN_DIR + viewDir);
  float specSharp = pow(max(0.0, dot(nw, halfV)), 56.0);
  float sparkle = pow(max(0.0, dot(nw, normalize(SUN_DIR + vec3(0.04, 0.18, 0.08) + viewDir))), 22.0) * smoothstep(0.54, 0.86, w2);

  float effLight = sunVis * cloudLit;
  vec3 col = mix(baseWater * vec3(0.20, 0.36, 0.60), baseWater * vec3(1.14, 1.15, 1.12), clamp(effLight, 0.0, 1.0));
  col = mix(col, vec3(0.74, 0.95, 1.00), fresnel * (0.28 + 0.38 * effLight));
  col = mix(col, vec3(0.94, 0.99, 1.00), foam * (0.42 + 0.58 * effLight));
  col += vec3(1.00, 1.00, 1.00) * (specSharp * 1.95 + sparkle * 1.45) * effLight;
  col += vec3(0.78, 0.95, 1.00) * beamBoost * (0.30 + 1.25 * sparkle + 0.65 * fresnel) * sunVis;
  return col;
}

vec4 evalWaterfallsAndMist(vec3 ro, vec3 rd, float hitT) {
  vec3 accCol = vec3(0.0);
  float accA = 0.0;

  for (int i = 0; i < 3; i++) {
    if (uRes.x < 0.0) break;
    float fi = float(i);
    float zPlane = 21.6 + fi * 2.0;
    if (abs(rd.z) > 1e-4) {
      float tP = (zPlane - ro.z) / rd.z;
      if (tP > 0.5 && tP < hitT + 2.0) {
        vec3 pw = ro + rd * tP;
        if (pw.y > -0.4 && pw.y < 16.5 && pw.x > -8.5 && pw.x < 3.5) {
          float streams = 0.0;
          for (int k = 0; k < 6; k++) {
            if (uRes.x < 0.0) break;
            float fk = float(k);
            float sx = -6.0 + fk * 1.48 + sin(fk * 2.9 + fi * 1.7) * 0.35;
            float sw = 0.44 + 0.26 * hash12(vec2(fk, fi + 4.1));
            float colMask = exp(-pow((pw.x - sx) / sw, 2.0));
            float streak = fbm2(vec2(pw.x * 4.0 + fk * 1.9, pw.y * 0.46 + uFlow * (2.8 + 0.4 * fi)));
            float fineStr = vnoise(vec2(pw.x * 9.5, pw.y * 0.80 + uFlow * 4.0));
            float topFade = smoothstep(15.2 - fk * 0.5, 11.8 - fk * 0.4, pw.y);
            float botSplash = smoothstep(-0.2, 1.5, pw.y);
            streams += colMask * smoothstep(0.22, 0.72, streak * 0.72 + fineStr * 0.28) * topFade * botSplash;
          }
          streams = clamp(streams, 0.0, 1.0);
          vec3 fallCol = mix(vec3(0.56, 0.90, 1.00), vec3(1.02, 1.02, 1.02), smoothstep(0.30, 0.85, streams));
          float a = streams * (0.76 - fi * 0.14);
          accCol += (1.0 - accA) * fallCol * a;
          accA += (1.0 - accA) * a;
        }
      }
    }
  }

  for (int m = 0; m < 3; m++) {
    if (uRes.x < 0.0) break;
    float fm = float(m);
    float yMist = 1.2 + fm * 2.3;
    if (rd.y < -1e-4) {
      float tM = (yMist - ro.y) / rd.y;
      if (tM > 1.0 && tM < hitT + 3.0) {
        vec3 pm = ro + rd * tM;
        float distBasin = length((pm.xz - vec2(-2.6, 21.4)) * vec2(0.105, 0.088));
        if (distBasin < 1.45) {
          vec2 mp = pm.xz * 0.21 + vec2(uFlow * 0.05, -uFlow * 0.14 - fm * 2.3);
          float puff = fbm2(mp) * 0.65 + vnoise(mp * 2.2 - vec2(0.0, uFlow * 0.11)) * 0.35;
          float env = smoothstep(1.40, 0.08, distBasin);
          float ma = smoothstep(0.28, 0.74, puff) * env * (0.58 - fm * 0.10);
          vec3 mistCol = mix(vec3(0.54, 0.90, 1.00), vec3(1.00, 1.00, 1.00), puff);
          accCol += (1.0 - accA) * mistCol * ma;
          accA += (1.0 - accA) * ma;
        }
      }
    }
  }

  return vec4(accCol, clamp(accA, 0.0, 0.92));
}

// =========================================================================
// INDEPENDENT HIGH-ALTITUDE SOARING WHITE BIRDS (ZERO mouse tether!)
// =========================================================================
float evalBirdShape(vec2 q, float flap, float scale) {
  q /= scale;
  float ax = abs(q.x);
  if (ax > 1.55 || abs(q.y) > 1.05) return 0.0;

  float wingArc = sin(ax * 2.30) * (0.24 + 0.30 * flap) - ax * ax * 0.10;
  float wingThick = mix(0.155, 0.045, smoothstep(0.0, 1.30, ax)) * smoothstep(1.42, 1.05, ax);
  float dWing = abs(q.y - wingArc) - wingThick;

  float dBody = length(vec2(q.x * 2.3, q.y * 1.15 - 0.02)) - 0.27;
  float d = min(dWing, dBody);
  return smoothstep(0.06, -0.02, d);
}

vec3 addSoaringBirds(vec3 col, vec2 p, float aspect) {
  for (int i = 0; i < 4; i++) {
    if (uRes.x < 0.0) break;
    float fi = float(i);
    float speed = 0.020 + fi * 0.005;
    float prog = fract(uTime * speed + fi * 0.27 + 0.14);
    vec2 startPos = (i == 0) ? vec2(-0.76, -0.44) :
                    (i == 1) ? vec2(-0.48,  0.10) :
                    (i == 2) ? vec2( 0.12, -0.36) :
                               vec2(-0.24,  0.30);
    vec2 dir = normalize(vec2(0.76, 0.40 + 0.12 * sin(fi * 3.1)));
    vec2 bPos = startPos + dir * (prog * 1.85 - 0.32);
    bPos += vec2(sin(uTime * 0.42 + fi * 2.2) * 0.020, cos(uTime * 0.35 + fi * 1.7) * 0.014);
    float bScale = (i == 0) ? 0.024 : (0.014 + 0.004 * fract(fi * 1.618));

    float glideCycle = smoothstep(-0.2, 0.5, sin(uTime * 0.65 + fi * 2.4));
    float flap = sin(uTime * 6.4 + fi * 3.7) * (0.28 + 0.72 * glideCycle);

    vec2 q = p - bPos;
    float ang = atan(dir.y, dir.x) - 0.55;
    float ca = cos(ang), sa = sin(ang);
    vec2 qr = vec2(ca * q.x + sa * q.y, -sa * q.x + ca * q.y);

    float fade = smoothstep(0.0, 0.08, prog) * smoothstep(1.0, 0.90, prog);
    float shd = evalBirdShape(qr - vec2(-0.015, -0.018), flap * 0.8, bScale * 0.92);
    col *= (1.0 - shd * 0.22 * fade);

    float bird = evalBirdShape(qr, flap, bScale);
    vec3 birdCol = mix(vec3(0.82, 0.92, 1.00), vec3(1.10, 1.08, 1.04), smoothstep(-0.005, 0.009, qr.y));
    col = mix(col, birdCol, bird * fade * 0.97);
  }

  for (int wIdx = 0; wIdx < 3; wIdx++) {
    if (uRes.x < 0.0) break;
    vec4 w = (wIdx == 0) ? uW0 : (wIdx == 1 ? uW1 : uW2);
    if (w.w > 0.003) {
      vec2 origin = vec2(w.x * aspect * 0.5, -w.y * 0.5);
      for (int b = 0; b < 3; b++) {
        if (uRes.x < 0.0) break;
        float fb = float(b);
        float a0 = fb * 2.15 + float(wIdx) * 1.4 + 0.4;
        float tAge = w.z;
        float rad = 0.025 + tAge * (0.25 + 0.05 * fb);
        float ang = a0 + tAge * (1.88 + 0.25 * fb);
        vec2 bPos = origin + vec2(cos(ang) * rad, sin(ang) * rad * 0.72 + tAge * 0.13);
        float bScale = (0.011 + 0.014 * smoothstep(0.0, 0.85, tAge)) * (0.88 + 0.20 * fb);
        float flap = sin(uTime * 10.5 + fb * 2.3 + float(wIdx)) * (1.0 - 0.42 * tAge);

        vec2 vel = vec2(-sin(ang), cos(ang) * 0.72 + 0.34);
        float hAng = atan(vel.y, vel.x) - 1.57;
        float ca = cos(hAng), sa = sin(hAng);
        vec2 q = p - bPos;
        vec2 qr = vec2(ca * q.x + sa * q.y, -sa * q.x + ca * q.y);

        float bird = evalBirdShape(qr, flap, bScale);
        float bFade = smoothstep(0.0, 0.10, tAge) * smoothstep(1.0, 0.62, tAge);
        col = mix(col, vec3(1.12, 1.10, 1.05), bird * bFade * 0.96);
      }
    }
  }
  return col;
}

// Fast height-only shadow oracle (keeps crisp building shadows without nesting a 2nd full DDA/box/cyl pass!)
float approxBuildingTop(vec2 cid) {
  vec2 wc = (cid + 0.5) * CELL;
  if (0.58 * wc.x + 0.45 * wc.y - 14.2 > -0.30) return 0.0;
  float cx = canalCenter(wc.y);
  float cw = canalHalfWidth(wc.y);
  float adx = abs(wc.x - cx);
  if (wc.y > 22.8) {
    if (abs(wc.x + 2.2) < 4.6 && wc.y < 26.8) return 2.6;
    vec2 upId = floor((cid + 100.0) / 2.0);
    float uH = hash12(upId + 17.9);
    return 3.4 + 4.8 * uH + smoothstep(23.0, 32.0, wc.y) * 2.4;
  }
  if (abs(cid.y - 7.0) < 0.5 && adx < cw + 1.9) return 1.88;
  if (adx < cw - 0.15) return 0.0;
  if (max(abs(cid.x - 5.5) - 1.6, abs(cid.y - 4.5) - 1.6) < 0.0) {
    if (max(abs(cid.x - 5.5) - 0.6, abs(cid.y - 4.5) - 0.6) < 0.0) return 10.4;
    return (cid.x == 4.0 && cid.y == 3.0) ? 0.0 : 3.2;
  }
  if (max(abs(cid.x - 4.5) - 1.6, abs(cid.y - 9.5) - 1.6) < 0.0) {
    if (cid.x == 4.0 && cid.y == 9.0) return 0.0;
    return (cid.y >= 10.0 && cid.x >= 4.0) ? 5.25 : 4.1;
  }
  if (max(abs(cid.x - 8.0) - 2.1, abs(cid.y - 7.0) - 1.1) < 0.0) return 0.0;
  if (max(abs(cid.x + 7.5) - 1.6, abs(cid.y - 3.5) - 1.6) < 0.0) {
    return (cid.x == -6.0) ? 2.38 : (cid.y >= 3.0 ? 2.95 : 0.0);
  }
  float dx = wc.x - cx;
  if (dx < 0.0 && adx < cw + 3.8 && wc.y > -4.5 && wc.y < 14.5) return 0.0;
  if (dx > 0.0 && adx < cw + 3.6 && wc.y > -10.5 && wc.y < 2.8) return 0.0;
  vec2 sbId = floor((cid + 400.0) / 4.0);
  vec2 sbSub = mod(cid + 400.0, 4.0);
  if (sbSub.x > 2.5 || sbSub.y > 2.5) return 0.0;
  float sbH = hash12(sbId + 19.3);
  float sbH2 = hash12(sbId * 1.9 + 73.1);
  if (sbH > 0.52 && sbSub.x == 1.0 && sbSub.y == 1.0) return 0.0;
  if (sbH2 < 0.28 && sbSub.x == 2.0 && sbSub.y == 0.0) return 0.0;
  float wingStep = (sbSub.y > 1.5 && sbH2 > 0.48) ? 0.88 : 0.0;
  float baseH = mix(1.65, 3.55, sbH) + wingStep;
  float nearHero = smoothstep(10.0, 4.5, length(wc - vec2(9.2, 7.6)));
  baseH = mix(baseH, min(baseH, 2.55), nearHero);
  return baseH + smoothstep(13.0, 22.0, wc.y) * 1.15 * sbH2;
}

float calcFastSunShadow(vec3 hitPos) {
  vec3 rRo = hitPos + SUN_DIR * 0.22;
  float sMax = min(max(0.5, (11.5 - rRo.y) / SUN_DIR.y), 16.0);
  float dt = sMax / 11.0;
  for (int i = 0; i < 11; i++) {
    if (uRes.x < 0.0) break;
    vec3 sp = rRo + SUN_DIR * (dt * (float(i) + 0.5));
    if (sp.y > 11.2) break;
    float topH = approxBuildingTop(floor(sp.xz / CELL));
    if (topH > sp.y + 0.04) return 0.0;
  }
  float dM = 0.58 * rRo.x + 0.45 * rRo.z - 14.2;
  if (dM > -4.0) {
    vec3 spM = rRo + SUN_DIR * clamp((-dM + 0.8) / 0.147, 0.15, 7.5);
    float dChk = 0.58 * spM.x + 0.45 * spM.z - 14.2;
    if (dChk > 0.0 && spM.y < dChk * 1.18 + 0.55) return 0.14;
  }
  return 1.0;
}

void main() {
  vec2 uv = vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) / uRes;
  float aspect = uRes.x / max(1.0, uRes.y);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);

  float hoverX = sin(uTime * 0.21) * 0.24;
  float hoverY = cos(uTime * 0.27) * 0.16;
  float hoverZ = sin(uTime * 0.17 + 1.1) * 0.20;

  float roamX = sin(uTime * 0.12) * 2.85 * uRoam;
  float roamY = sin(uTime * 0.085 + 0.8) * 2.05 * uRoam;
  float roamZ = sin(uTime * 0.105) * 4.85 * uRoam;

  vec2 m = clamp(uMouse, vec2(-1.0), vec2(1.0));
  vec3 ro = vec3(-13.8 + hoverX + roamX - m.x * 2.15, 30.8 + hoverY + roamY + m.y * 1.35, -14.8 + hoverZ + roamZ + m.x * 1.25);
  vec3 target = vec3(0.4 + roamX * 0.42 + m.x * 1.55, 0.5, 8.2 + roamZ * 0.72 - m.y * 2.25);

  vec3 fwd = normalize(target - ro);
  vec3 worldUp = vec3(0.0, 1.0, 0.0);
  vec3 right = normalize(cross(worldUp, fwd));
  vec3 up = cross(fwd, right);

  float focal = 1.62;
  vec3 rd = normalize(right * p.x + up * p.y + fwd * focal);

  float tCeil = (rd.y < -1e-4) ? max(0.0, (H_CEIL - ro.y) / rd.y) : 0.0;
  float tWater = (rd.y < -1e-4) ? (0.0 - ro.y) / rd.y : 165.0;
  float tFar = min(tWater, 120.0);

  // 1) Primary building DDA pass (flat single loop — zero outer rayPass nesting!)
  bool hitB = false;
  float bHitT = -1.0;
  vec3 bHitN = vec3(0.0, 1.0, 0.0);
  float bType = 0.0;
  vec2 bCid = vec2(0.0);
  float bSeed = 0.0;
  vec2 bZone = vec2(0.0);

  vec3 p0 = ro + rd * tCeil;
  vec2 mapPos = floor(p0.xz / CELL);
  vec2 rdG = rd.xz / CELL;
  vec2 stepDir = sign(rdG);
  vec2 safeRdG = rdG + vec2(1e-6) * step(abs(rdG), vec2(1e-6));
  vec2 deltaDist = abs(1.0 / safeRdG);
  vec2 sideDist = ((mapPos + step(vec2(0.0), rdG)) - p0.xz / CELL) / safeRdG;

  float tCur = tCeil;
  vec3 rdLoc = vec3(rd.x / CELL, rd.y, rd.z / CELL);
  vec3 invRdLoc = 1.0 / (rdLoc + vec3(1e-6) * step(abs(rdLoc), vec3(1e-6)));

  for (int i = 0; i < 74; i++) {
    if (tCur >= tFar) break;
    float tNextCell = tCeil + min(sideDist.x, sideDist.y);
    float segEnd = min(tNextCell, tFar);

    float yA = ro.y + rd.y * tCur;
    float yB = ro.y + rd.y * segEnd;
    if (min(yA, yB) <= 13.5 && max(yA, yB) >= -0.05) {
      vec3 bMin, bMax, cMin, cMax;
      float cType, cSeed;
      vec2 cZone;
      getCellGeom(mapPos, bMin, bMax, cMin, cMax, cType, cSeed, cZone);

      if (cType > 0.5) {
        vec3 roLoc = vec3(ro.x / CELL - mapPos.x, ro.y, ro.z / CELL - mapPos.y);
        float bestCellT = -1.0;
        vec3 bestCellN = vec3(0.0, 1.0, 0.0);

        if (cType == 2.0) {
          vec3 nCyl;
          float tCyl = hitCylinder(roLoc, rdLoc, bMin.xy, bMin.z, bMax.y, tCur - 0.002, segEnd + 0.002, nCyl);
          if (tCyl >= 0.0) { bestCellT = tCyl; bestCellN = nCyl; }
        } else {
          vec3 n1;
          float t1 = hitBox(roLoc, rdLoc, invRdLoc, bMin, bMax, tCur - 0.002, segEnd + 0.002, n1);
          if (t1 >= 0.0) { bestCellT = t1; bestCellN = n1; }
          if (cMax.y > cMin.y + 0.01) {
            vec3 n2;
            float t2 = hitBox(roLoc, rdLoc, invRdLoc, cMin, cMax, tCur - 0.002, segEnd + 0.002, n2);
            if (t2 >= 0.0 && (bestCellT < 0.0 || t2 < bestCellT)) {
              bestCellT = t2; bestCellN = n2;
            }
          }
        }

        if (bestCellT >= 0.0) {
          hitB = true;
          bHitT = bestCellT;
          bHitN = bestCellN;
          bType = cType;
          bCid = mapPos;
          bSeed = cSeed;
          bZone = cZone;
          break;
        }
      }
    }

    if (sideDist.x < sideDist.y) {
      sideDist.x += deltaDist.x;
      mapPos.x += stepDir.x;
    } else {
      sideDist.y += deltaDist.y;
      mapPos.y += stepDir.y;
    }
    tCur = tNextCell;
  }

  // 2) Trace Giant Top-Right Sloped Ribbed Megastructure Wall
  vec3 mHitN; float mRib, mTier;
  float mHitT = traceMegaWall(ro, rd, max(0.0, tCeil - 2.0), hitB ? bHitT : tFar, mHitN, mRib, mTier);

  // 3) Trace Deep Pine-Emerald Overgrown Forest Canopy
  float maxFolT = tFar;
  if (hitB) maxFolT = min(maxFolT, bHitT);
  if (mHitT > 0.0) maxFolT = min(maxFolT, mHitT);
  vec3 fHitN; float fCrownLit;
  float fHitT = traceFoliage(ro, rd, tCeil, maxFolT, fHitN, fCrownLit);

  float hitT = tWater;
  int hitKind = 0;
  if (hitB && bHitT < hitT) { hitT = bHitT; hitKind = 1; }
  if (mHitT > 0.0 && mHitT < hitT) { hitT = mHitT; hitKind = 2; }
  if (fHitT > 0.0 && fHitT < hitT) { hitT = fHitT; hitKind = 3; }

  vec3 hitPos = ro + rd * hitT;
  float sunVis = calcFastSunShadow(hitPos);

  float beamBoost = 0.0;
  float cloudLit = evalCloudLight(hitPos, ro, fwd, right, up, focal, aspect, beamBoost);

  vec3 col;
  if (hitKind == 1) {
    col = shadeBuilding(hitPos, bHitN, bType, bCid, bSeed, bZone, sunVis, cloudLit, beamBoost);
  } else if (hitKind == 2) {
    col = shadeMegaWall(hitPos, mHitN, mRib, mTier, sunVis, cloudLit, beamBoost);
  } else if (hitKind == 3) {
    col = shadeFoliage(hitPos, fHitN, fCrownLit, sunVis, cloudLit, beamBoost);
  } else {
    float cx = canalCenter(hitPos.z);
    float cw = canalHalfWidth(hitPos.z);
    float adx = abs(hitPos.x - cx);
    vec3 waterCol = shadeWater(hitPos, rd, sunVis, cloudLit, beamBoost);
    if (adx < cw + 0.55) {
      col = waterCol;
    } else {
      float rubble = smoothstep(0.46, 0.78, fbm2(hitPos.xz * 0.55 + vec2(2.3, 4.1)));
      vec3 wetConc = mix(vec3(0.24, 0.36, 0.48), vec3(0.68, 0.48, 0.25), smoothstep(0.48, 0.80, vnoise(hitPos.xz * 0.85)));
      vec3 streetCol = mix(wetConc * vec3(0.16, 0.32, 0.54), wetConc * vec3(1.10, 1.05, 0.96), sunVis * cloudLit);
      col = mix(waterCol, streetCol, rubble * 0.42);
    }
  }

  // 4) Composite Towering Top-Left Waterfalls & Radiant Backlit Turquoise Mist
  vec4 wf = evalWaterfallsAndMist(ro, rd, hitT);
  col = col * (1.0 - wf.a) + wf.rgb;

  // 5) Crisp High-Altitude Aerial Perspective
  float distHaze = smoothstep(42.0, 88.0, hitT);
  col = mix(col, vec3(0.46, 0.80, 0.98), distHaze * 0.30);

  // 6) Diagonal Volumetric Crepuscular Sunbeam Shafts on Click
  vec2 ndc = (uv - 0.5) * 2.0;
  for (int i = 0; i < 3; i++) {
    vec4 w = (i == 0) ? uW0 : (i == 1 ? uW1 : uW2);
    if (w.w > 0.002) {
      vec2 wPos = vec2(w.x, -w.y);
      vec2 rel = (ndc - wPos) * vec2(aspect * 0.55, 1.0);
      vec2 sAxis = normalize(vec2(0.54, 0.84));
      float along = dot(rel, sAxis);
      float perp  = abs(dot(rel, vec2(-sAxis.y, sAxis.x)));
      float width = 0.09 + max(0.0, along) * 0.24 + w.z * 0.16;
      float shaft = exp(-pow(perp / width, 2.0)) * smoothstep(-0.22, 0.18, along) * smoothstep(1.38, 0.20, along);
      float rays = 0.70 + 0.30 * sin(perp * 30.0 + uTime * 1.4 + float(i) * 2.1);
      col += vec3(0.92, 0.98, 1.00) * shaft * rays * w.w * 0.28;
    }
  }

  // 7) Independent High-Altitude Soaring White Birds
  col = addSoaringBirds(col, p, aspect);

  float _uKeep = (uEnergy) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.45), 1.0 + _uKeep);
}
