#version 460 core
#include <flutter/runtime_effect.glsl>

out vec4 fragColor;

    uniform vec2 uRes;
    uniform float uTime;
    uniform vec2 uMouse;
    uniform float uPitch;
    uniform float uYaw;
    uniform float uFlow;
    uniform float uEnergy;
    uniform vec4 uW0;
    uniform vec4 uW1;
    uniform vec4 uW2;

    const float PI = 3.14159265359;
    const float TWO_PI = 6.28318530718;
    const float R_CYL = 28.0;
    const float N_V = 320.0;              // exact integer cells around circumference
    const float CS_U = 0.56;              // axial cell width
    const float V_SCALE = N_V / TWO_PI;   // 50.92958 cells per radian
    const float H_MAX = 2.45;             // canopy ceiling (strictly below camera altitude!)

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
      float a = hash12(i);
      float b = hash12(i + vec2(1.0, 0.0));
      float c = hash12(i + vec2(0.0, 1.0));
      float d = hash12(i + vec2(1.0, 1.0));
      return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    }

    float fbm(vec2 p) {
      float s = 0.0;
      float a = 0.52;
      mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
      for (int i = 0; i < 4; i++) {
        if (uRes.x < 0.0) break;
        s += a * vnoise(p);
        p = m * p * 2.04 + vec2(11.3, 7.1);
        a *= 0.50;
      }
      return s;
    }

    float waveEnv(float age) {
      if (age < 0.0 || age > 4.2) return 0.0;
      return smoothstep(0.0, 0.22, age) * exp(-age * 0.82);
    }

    float getZone(float iu, float iv) {
      float ivw = mod(iv, N_V);
      float bv = mod(ivw, 64.0);
      if (iu >= -15.0 && iu <= -14.0) return 1.0;
      if (bv >= 59.0 && bv <= 60.0) return 2.0;
      if (iu >= 2.0 && iu <= 7.0 && ((ivw >= 36.0 && ivw <= 39.0) || (ivw >= 100.0 && ivw <= 103.0))) {
        return 3.0;
      }
      if (iu >= 27.0) return 5.0;
      if (iu >= 16.0) return 4.0;
      return 0.0;
    }

    void getCellBuilding(
      float iu, float iv,
      out vec3 bMin, out vec3 bMax,
      out vec3 cMin, out vec3 cMax,
      out float bType, out float bTone
    ) {
      float ivw = mod(iv, N_V);
      vec2 cid = vec2(iu, ivw);
      float zone = getZone(iu, iv);

      bMin = vec3(0.0); bMax = vec3(0.0);
      cMin = vec3(0.0); cMax = vec3(0.0);
      bType = 0.0;
      bTone = hash12(cid + 19.7);

      if (zone == 1.0 || zone == 2.0) return;
      if (zone == 3.0) { bType = 3.0; return; }

      float su = mod(iu, 4.0);
      float sv = mod(ivw, 4.0);
      vec2 sbId = floor(vec2(iu, ivw) * 0.25);
      float sbHash = hash12(sbId + 4.3);
      float sbHash2 = hash12(sbId * 1.7 + 91.2);

      float padL = (su < 0.5) ? 0.22 : 0.08;
      float padR = (su > 2.5) ? 0.22 : 0.08;
      float padB = (sv < 0.5) ? 0.22 : 0.08;
      float padT = (sv > 2.5) ? 0.22 : 0.08;

      if (iu == -16.0) padR = 0.28;
      if (iu == -13.0) padL = 0.28;

      vec2 h2 = hash22(cid);
      float h3 = hash12(cid + 73.1);

      if (zone == 5.0) {
        if (sbHash > 0.78 && su >= 0.5 && su <= 2.5 && sv >= 0.5 && sv <= 2.5 && h2.x > 0.35) {
          bMin = vec3(0.16, 0.16, 0.0);
          bMax = vec3(0.84, 0.84, 0.10 + 0.08 * h2.y);
          bType = 6.0;
          bTone = 0.94;
        }
        return;
      }

      if (zone == 4.0) {
        if (sbHash < 0.22) return;
        if (h2.x > 0.34) {
          float w = 0.30 + 0.16 * h2.y;
          float d = 0.30 + 0.16 * h3;
          bMin = vec3(max(padL, 0.5 - 0.5 * w), max(padB, 0.5 - 0.5 * d), 0.0);
          bMax = vec3(min(1.0 - padR, 0.5 + 0.5 * w), min(1.0 - padT, 0.5 + 0.5 * d), 0.12 + 0.13 * h2.y);
          bType = 4.0;
        }
        return;
      }

      float cbdLeft = smoothstep(-14.5, -18.5, iu) * smoothstep(-36.0, -25.0, iu);
      float cbdFlank = exp(-pow((iu + 11.2) / 3.0, 2.0)) * smoothstep(28.0, 46.0, ivw) * smoothstep(106.0, 82.0, ivw);
      float cbdFar = smoothstep(-9.0, -16.0, iu) * exp(-pow((ivw - 114.0) / 30.0, 2.0)) * 0.78;
      float cbd = clamp(cbdLeft + cbdFlank * 0.92 + cbdFar, 0.0, 1.0);

      // Iconic White U/E/Courtyard Civic Complexes
      if (cbd < 0.22 && iu >= -2.0 && iu <= 15.5 && sbHash > 0.68 && sbHash < 0.87) {
        bool isInner = (su >= 0.5 && su <= 2.5 && sv >= 0.5 && sv <= 2.5);
        if (isInner && !(su > 1.5 && sv < 1.5 && sbHash2 > 0.45)) return;
        if (su > 2.5 && sv >= 0.5 && sv <= 2.5 && sbHash2 > 0.5) return;
        bMin = vec3(padL, padB, 0.0);
        bMax = vec3(1.0 - padR, 1.0 - padT, 0.15 + 0.08 * sbHash2);
        bType = 6.0;
        bTone = 0.95;
        return;
      }

      if (cbd < 0.28 && sbHash < 0.15) {
        if (h2.x < 0.82) return;
      }

      // Monumental CBD Skyscrapers flanking the sweeping expressway
      if (cbd > 0.24) {
        vec2 plotId = floor(vec2(iu, ivw) * 0.5);
        float pH1 = hash12(plotId + 17.3);
        float pH2 = hash12(plotId * 1.9 + 53.7);
        float pH3 = hash12(plotId * 2.7 + 88.1);
        float pu = mod(iu, 2.0);
        float pv = mod(ivw, 2.0);

        if (pH1 > (0.62 - 0.26 * cbd)) {
          bool isTowerCell = (pH3 > 0.42) ? (pu < 0.5 && pv < 0.5) : (pu < 0.5 || (pv < 0.5 && pH3 < 0.22));
          if (isTowerCell) {
            float tall = pow(pH2, 0.86);
            float hTower = mix(0.75, 2.24, tall * (0.48 + 0.52 * cbd));
            float mL = max(padL, 0.05);
            float mR = max(padR, 0.05);
            float mB = max(padB, 0.05);
            float mT = max(padT, 0.05);
            bMin = vec3(mL, mB, 0.0);
            bMax = vec3(max(mL + 0.46, 1.0 - mR), max(mB + 0.46, 1.0 - mT), hTower);
            bType = 1.0;
            bTone = 0.28 + 0.72 * pH2;

            if (hTower > 1.05) {
              float ins = 0.11 + 0.06 * pH3;
              cMin = vec3(bMin.x + ins, bMin.y + ins, hTower);
              cMax = vec3(max(bMin.x + ins + 0.16, bMax.x - ins),
                          max(bMin.y + ins + 0.16, bMax.y - ins),
                          min(H_MAX - 0.06, hTower + 0.16 + 0.16 * pH3));
            }
            return;
          } else if (h2.x > 0.35) {
            bMin = vec3(padL + 0.04, padB + 0.04, 0.0);
            bMax = vec3(1.0 - padR - 0.04, 1.0 - padT - 0.04, 0.16 + 0.24 * h2.y);
            bType = 2.0;
            return;
          } else {
            return;
          }
        }
      }

      if (h2.x < 0.10) return;
      float hMid = 0.10 + 0.24 * pow(h2.y, 1.55) + 0.12 * cbd;
      if (h3 > 0.46) {
        float split = 0.46 + 0.08 * (h2.x - 0.5);
        if (h2.y > 0.5) {
          bMin = vec3(padL, padB, 0.0);
          bMax = vec3(split - 0.04, 1.0 - padT, hMid);
          cMin = vec3(split + 0.04, padB + 0.03, 0.0);
          cMax = vec3(1.0 - padR, 1.0 - padT - 0.03, hMid * (0.60 + 0.55 * h3));
        } else {
          bMin = vec3(padL, padB, 0.0);
          bMax = vec3(1.0 - padR, split - 0.04, hMid);
          cMin = vec3(padL + 0.03, split + 0.04, 0.0);
          cMax = vec3(1.0 - padR - 0.03, 1.0 - padT, hMid * (0.62 + 0.52 * h2.x));
        }
      } else {
        bMin = vec3(padL + 0.02, padB + 0.02, 0.0);
        bMax = vec3(1.0 - padR - 0.02, 1.0 - padT - 0.02, hMid);
        if (hMid > 0.20 && h3 > 0.18) {
          cMin = vec3(bMin.x + 0.14, bMin.y + 0.14, hMid);
          cMax = vec3(max(bMin.x + 0.24, bMax.x - 0.14),
                      max(bMin.y + 0.24, bMax.y - 0.14),
                      hMid + 0.055);
        }
      }
      bType = 2.0;
    }

    bool intersectBox(vec3 orig, vec3 vel, vec3 bMin, vec3 bMax, float dtMax, out float tHit, out vec3 nHit) {
      if (bMax.z <= bMin.z + 1e-4) return false;
      vec3 safeVel = vec3(
        abs(vel.x) < 1e-6 ? (vel.x >= 0.0 ? 1e-6 : -1e-6) : vel.x,
        abs(vel.y) < 1e-6 ? (vel.y >= 0.0 ? 1e-6 : -1e-6) : vel.y,
        abs(vel.z) < 1e-6 ? (vel.z >= 0.0 ? 1e-6 : -1e-6) : vel.z
      );
      vec3 invV = 1.0 / safeVel;
      vec3 t0 = (bMin - orig) * invV;
      vec3 t1 = (bMax - orig) * invV;
      vec3 tLo = min(t0, t1);
      vec3 tHi = max(t0, t1);
      float tNear = max(max(tLo.x, tLo.y), tLo.z);
      float tFar  = min(min(tHi.x, tHi.y), tHi.z);

      if (tFar < max(tNear, 0.0) || tNear > dtMax || tNear < -0.04) return false;
      tHit = max(tNear, 0.0);
      if (tLo.z >= tLo.x && tLo.z >= tLo.y) {
        nHit = vec3(0.0, 0.0, vel.z > 0.0 ? -1.0 : 1.0);
      } else if (tLo.x >= tLo.y) {
        nHit = vec3(vel.x > 0.0 ? -1.0 : 1.0, 0.0, 0.0);
      } else {
        nHit = vec3(0.0, vel.y > 0.0 ? -1.0 : 1.0, 0.0);
      }
      return true;
    }

    float stadiumHeight(float gu, float gv, out float stPart) {
      float ivw = mod(gv, N_V);
      float vc = (ivw < 64.0) ? 38.0 : 102.0;
      vec2 q = vec2((gu - 5.0) / 2.45, (ivw - vc) / 1.48);
      float d = length(vec2(max(abs(q.x) - 0.36, 0.0), q.y));
      if (d > 0.56 && d < 0.96) {
        stPart = 1.0;
        float arch = 1.0 - abs((d - 0.76) / 0.20);
        return 0.22 + 0.09 * smoothstep(0.0, 1.0, arch);
      }
      if (d <= 0.56) {
        stPart = 2.0;
        return 0.0;
      }
      stPart = 0.0;
      return 0.0;
    }

    // Organic wind-swept cumulus billows
    float cloudField(float u, float theta, float t) {
      vec2 baseP = vec2(u * 0.058 - t * 0.022, theta * 2.35);
      vec2 warp = vec2(
        fbm(baseP + vec2(3.2, 1.4)) - 0.5,
        fbm(baseP + vec2(8.7, 5.1)) - 0.5
      );
      vec2 wp = baseP + warp * 1.15;
      float billow = fbm(wp) * 0.68 + fbm(wp * 2.35 - vec2(t * 0.012, 0.9)) * 0.32;

      float wu = u + warp.x * 11.0;
      float wt = theta + warp.y * 0.32;

      float bandRight = smoothstep(5.0, 18.0, wu) * smoothstep(0.95, 1.38, wt) * smoothstep(2.05, 1.55, wt);
      float bandZenR  = smoothstep(0.0, 13.0, wu) * smoothstep(1.55, 1.92, wt) * smoothstep(2.48, 2.02, wt);
      float bandZenL  = smoothstep(-12.0, -24.0, wu) * smoothstep(1.55, 2.02, wt);

      float region = clamp(max(max(bandRight * 1.15, bandZenR * 1.15), bandZenL * 0.90), 0.0, 1.0);
      return clamp(smoothstep(0.35, 0.70, billow) * region, 0.0, 1.0);
    }

    vec3 shadeCityGround(float gu, float gv, float tDist, float t, float sunSweep) {
      float iu = floor(gu);
      float iv = floor(gv);
      float ivw = mod(iv, N_V);
      float fu = fract(gu);
      float fv = fract(gv);
      float zone = getZone(iu, iv);

      vec2 sbId = floor(vec2(iu, ivw) * 0.25);
      float sbHash = hash12(sbId + 4.3);
      float sbHash2 = hash12(sbId * 2.1 + 19.3);

      // 1. Sweeping White Curved Expressway (catches bright sunlit bloom!)
      if (zone == 1.0) {
        float ex = (gu + 15.0) * 0.5;
        vec3 deck = vec3(0.95, 0.97, 1.00);
        float edge = smoothstep(0.06, 0.14, ex) * smoothstep(0.06, 0.14, 1.0 - ex);
        deck = mix(vec3(0.50, 0.62, 0.78), deck, edge);
        float med = 1.0 - smoothstep(0.015, 0.045, abs(ex - 0.5));
        deck = mix(deck, vec3(0.68, 0.78, 0.90), med * 0.72);
        float lane = 1.0 - smoothstep(0.008, 0.022, min(abs(ex - 0.28), abs(ex - 0.72)));
        deck = mix(deck, vec3(1.0, 1.0, 1.0), lane * step(0.45, fract(gv * 1.5)) * 0.35);

        float laneA = smoothstep(0.05, 0.01, abs(ex - 0.31));
        float laneB = smoothstep(0.05, 0.01, abs(ex - 0.69));
        float carA = step(0.88, fract(gv * 0.62 - t * 0.85 + hash12(vec2(floor(gv * 0.62 - t * 0.85), 3.0))));
        float carB = step(0.89, fract(gv * 0.58 + t * 0.72 + hash12(vec2(floor(gv * 0.58 + t * 0.72), 7.0))));
        deck = mix(deck, vec3(0.38, 0.50, 0.65), (laneA * carA + laneB * carB) * 0.55);
        deck += vec3(0.32, 0.36, 0.42) * sunSweep * 0.70;
        return deck;
      }

      // 2. Grand Horizontal Axial Boulevard (luminous river of light in high-altitude bloom!)
      if (zone == 2.0) {
        float bv = (mod(gv, 64.0) - 59.0) * 0.5;
        vec3 deck = vec3(0.96, 0.98, 1.00);
        float edge = smoothstep(0.05, 0.14, bv) * smoothstep(0.05, 0.14, 1.0 - bv);
        deck = mix(vec3(0.50, 0.62, 0.78), deck, edge);
        float med = 1.0 - smoothstep(0.015, 0.042, abs(bv - 0.5));
        deck = mix(deck, vec3(0.69, 0.79, 0.91), med * 0.68);
        float tr = smoothstep(0.06, 0.01, abs(bv - 0.32)) * step(0.90, fract(gu * 0.55 - t * 0.95));
        deck = mix(deck, vec3(0.36, 0.48, 0.62), tr * 0.50);
        deck += vec3(0.30, 0.34, 0.40) * sunSweep * 0.70;
        return deck;
      }

      // 3. Oval Stadium Pitch
      if (zone == 3.0) {
        float stPart;
        stadiumHeight(gu, gv, stPart);
        if (stPart > 1.5) {
          float ivw2 = mod(gv, N_V);
          float vc = (ivw2 < 64.0) ? 38.0 : 102.0;
          vec2 q = vec2((gu - 5.0) / 2.45, (ivw2 - vc) / 1.48);
          float d = length(vec2(max(abs(q.x) - 0.36, 0.0), q.y));
          vec3 field = vec3(0.32, 0.48, 0.58);
          vec3 stands = vec3(0.46, 0.58, 0.72);
          return mix(field, stands, smoothstep(0.28, 0.50, d));
        }
        return vec3(0.70, 0.77, 0.84);
      }

      float su = mod(gu, 4.0);
      float sv = mod(gv, 4.0);
      float majorRd = step(su, 0.24) + step(3.76, su) + step(sv, 0.24) + step(3.76, sv);
      float minorRd = step(fu, 0.075) + step(0.925, fu) + step(fv, 0.075) + step(0.925, fv);

      float nearWarm = 1.0 - smoothstep(10.0, 28.0, tDist);
      vec3 parcel = mix(vec3(0.74, 0.81, 0.89), vec3(0.78, 0.80, 0.81), nearWarm * 0.65);

      if (zone == 5.0) {
        vec2 bigId = floor(vec2(iu, ivw) * 0.125);
        float bh = hash12(bigId + 31.4);
        vec3 pA = vec3(0.62, 0.75, 0.88);
        vec3 pB = vec3(0.71, 0.76, 0.85);
        vec3 pC = vec3(0.76, 0.74, 0.69);
        vec3 pD = vec3(0.58, 0.72, 0.78);
        parcel = (bh < 0.28) ? pA : ((bh < 0.56) ? pB : ((bh < 0.78) ? pC : pD));
        float fEdge = step(mod(gu, 8.0), 0.18) + step(mod(gv, 8.0), 0.18);
        parcel = mix(parcel, vec3(0.88, 0.93, 0.99), clamp(fEdge, 0.0, 1.0) * 0.55);
        return parcel;
      } else if (zone == 4.0) {
        vec3 lawn = mix(vec3(0.51, 0.65, 0.61), vec3(0.59, 0.70, 0.67), sbHash2);
        float path = step(abs(fu - 0.5), 0.038) + step(abs(fv - 0.5), 0.038);
        parcel = mix(lawn, vec3(0.76, 0.83, 0.87), clamp(path, 0.0, 1.0) * 0.38);
      } else {
        if (sbHash < 0.10) {
          parcel = mix(vec3(0.80, 0.73, 0.56), vec3(0.74, 0.69, 0.54), sbHash2);
        } else if (sbHash < 0.16) {
          float trees = smoothstep(0.35, 0.75, vnoise(vec2(gu, gv) * 5.2));
          parcel = mix(vec3(0.38, 0.52, 0.45), vec3(0.54, 0.66, 0.58), trees);
        } else if (sbHash > 0.68 && sbHash < 0.87 && iu >= -2.0 && iu <= 15.5) {
          parcel = vec3(0.46, 0.59, 0.74);
        } else {
          parcel = mix(vec3(0.68, 0.74, 0.81), vec3(0.78, 0.82, 0.86), sbHash2);
        }
      }

      vec3 roadCol = mix(vec3(0.28, 0.35, 0.44), vec3(0.39, 0.52, 0.68), smoothstep(10.0, 38.0, tDist));
      if (majorRd > 0.5) {
        float isCurb = step(0.16, su) * step(su, 0.24) + step(3.76, su) * step(su, 3.84);
        float treeDot = step(0.60, hash12(floor(vec2(gu * 4.0, gv * 4.0))));
        vec3 col = mix(roadCol, vec3(0.24, 0.38, 0.32), clamp(isCurb, 0.0, 1.0) * treeDot * 0.72);
        float midU = 1.0 - smoothstep(0.015, 0.04, min(su, 4.0 - su));
        float midV = 1.0 - smoothstep(0.015, 0.04, min(sv, 4.0 - sv));
        col = mix(col, vec3(0.74, 0.82, 0.91), max(midU, midV) * 0.34);
        return col;
      }
      if (minorRd > 0.5) {
        return mix(parcel, roadCol * 1.10, 0.64);
      }
      return parcel;
    }

    vec3 shadeBuilding(
      vec3 locP, vec3 locN, float bType, float bTone, float bHeight,
      float shadow, float sunSweep, float tDist
    ) {
      vec3 sunLoc = normalize(vec3(-0.76, -0.22, 0.61));
      float ndl = max(dot(locN, sunLoc), 0.0);
      float isRoof = step(0.5, locN.z);
      float nearWarm = 1.0 - smoothstep(10.0, 26.0, tDist);

      vec3 wallCol;
      vec3 roofCol;
      if (bType == 1.0) {
        wallCol = mix(vec3(0.68, 0.80, 0.93), vec3(0.90, 0.95, 0.99), bTone);
        roofCol = mix(vec3(0.84, 0.91, 0.97), vec3(0.97, 0.99, 1.00), bTone);
      } else if (bType == 6.0) {
        wallCol = vec3(0.91, 0.95, 0.99);
        roofCol = vec3(0.98, 0.99, 1.00);
      } else if (bType == 4.0) {
        wallCol = vec3(0.82, 0.85, 0.88);
        roofCol = mix(vec3(0.36, 0.44, 0.55), vec3(0.50, 0.57, 0.66), bTone);
      } else if (bType == 3.0) {
        wallCol = vec3(0.78, 0.84, 0.91);
        roofCol = vec3(0.94, 0.97, 0.99);
      } else {
        vec3 warmW = mix(vec3(0.74, 0.76, 0.78), vec3(0.90, 0.91, 0.92), bTone);
        vec3 coolW = mix(vec3(0.72, 0.80, 0.89), vec3(0.90, 0.94, 0.98), bTone);
        wallCol = mix(coolW, warmW, nearWarm * 0.65);
        roofCol = mix(wallCol * 1.04, vec3(0.95, 0.97, 0.99), 0.35);
      }

      vec3 albedo = mix(wallCol, roofCol, isRoof);

      if (isRoof < 0.5) {
        float floorBand = smoothstep(0.18, 0.36, fract(locP.z * 13.0));
        float horizCoord = (abs(locN.x) > 0.5) ? locP.y : locP.x;
        float colBand = smoothstep(0.10, 0.25, fract(horizCoord * 9.0));
        float winMask = (1.0 - floorBand * 0.76) * colBand;
        vec3 glassTint = (bType == 1.0) ? vec3(0.48, 0.68, 0.88) : vec3(0.42, 0.52, 0.65);
        float glassAmt = (bType == 1.0) ? 0.54 : 0.34;
        albedo = mix(albedo, glassTint, winMask * glassAmt);
        albedo *= mix(0.70, 1.0, smoothstep(0.0, 0.16, locP.z));
      } else {
        float rim = smoothstep(0.06, 0.16, min(min(locP.x, 1.0 - locP.x), min(locP.y, 1.0 - locP.y)));
        albedo *= mix(0.88, 1.03, rim);
      }

      vec3 skyAmb = vec3(0.50, 0.67, 0.88);
      vec3 sunLight = vec3(1.08, 1.06, 1.02);
      float lit = ndl * shadow;
      vec3 col = albedo * (skyAmb * 0.58 + sunLight * lit * 0.92);

      if (bType == 1.0 && isRoof < 0.5 && locN.x < -0.5) {
        col += vec3(0.14, 0.18, 0.24) * shadow;
      }
      col += vec3(0.28, 0.32, 0.38) * sunSweep * (0.45 + 0.55 * isRoof) * (0.4 + 0.6 * shadow);
      return col;
    }

    // =========================================================================
    // TRUE 3D CENTRAL ZERO-G AXIS HUB, SLEEK WHITE DOCKING RING & CABLES
    // =========================================================================
    float sdAxisHub(vec3 p, out float partId) {
      vec3 pr = p - vec3(-12.2, 0.0, 0.0);
      vec2 qRing = vec2(length(pr.yz) - 6.6, pr.x);
      vec2 dBox = abs(qRing) - vec2(0.17, 0.22);
      float dRing = length(max(dBox, 0.0)) + min(max(dBox.x, dBox.y), 0.0) - 0.025;

      vec2 qCol = vec2(length(pr.yz) - 1.35, pr.x);
      vec2 dCB = abs(qCol) - vec2(0.16, 0.34);
      float dCollar = length(max(dCB, 0.0)) + min(max(dCB.x, dCB.y), 0.0);

      vec3 pCap = p - vec3(clamp(p.x, -42.0, -8.8), 0.0, 0.0);
      float dTube = length(pCap) - 0.74;

      float ang = atan(pr.y, pr.z);
      float spAng = mod(ang + PI / 3.0, TWO_PI / 3.0) - PI / 3.0;
      float rPr = length(pr.yz);
      vec3 spP = vec3(pr.x, rPr * sin(spAng), rPr * cos(spAng) - 4.0);
      vec3 dsB = abs(spP) - vec3(0.065, 0.065, 2.55);
      float dSpokes = length(max(dsB, 0.0)) + min(max(dsB.x, max(dsB.y, dsB.z)), 0.0);

      float d = dRing;
      partId = 1.0;
      if (dCollar < d) { d = dCollar; partId = 2.0; }
      if (dTube < d)   { d = dTube;   partId = 2.0; }
      if (dSpokes < d) { d = dSpokes; partId = 3.0; }
      return d;
    }

    vec3 calcAxisNormal(vec3 p) {
      vec3 g = vec3(0.0);
      for (int i = 0; i < 6; i++) {
        if (uRes.x < 0.0) break;
        vec3 off = (i == 0) ? vec3( 0.02, 0.0, 0.0) :
                   (i == 1) ? vec3(-0.02, 0.0, 0.0) :
                   (i == 2) ? vec3(0.0,  0.02, 0.0) :
                   (i == 3) ? vec3(0.0, -0.02, 0.0) :
                   (i == 4) ? vec3(0.0, 0.0,  0.02) :
                              vec3(0.0, 0.0, -0.02);
        float dummy;
        float s = sdAxisHub(p + off, dummy);
        if (i == 0) g.x += s;
        else if (i == 1) g.x -= s;
        else if (i == 2) g.y += s;
        else if (i == 3) g.y -= s;
        else if (i == 4) g.z += s;
        else g.z -= s;
      }
      return normalize(g);
    }

    void traceAxisStructure(vec3 ro, vec3 rd, float maxT, float t, float pulseEnergy, inout vec3 col, inout float hitT) {
      vec3 oc = ro - vec3(-12.6, 0.0, 0.0);
      float bh = dot(oc, rd);
      float ch = dot(oc, oc) - 11.8 * 11.8;
      float dh = bh * bh - ch;

      if (dh > 0.0) {
        float t0 = max(1.0, -bh - sqrt(dh));
        float t1 = min(hitT, -bh + sqrt(dh));
        if (t1 > t0) {
          float tm = t0;
          for (int i = 0; i < 36; i++) {
            if (tm >= t1) break;
            vec3 pm = ro + rd * tm;
            float partId;
            float dist = sdAxisHub(pm, partId);
            if (dist < 0.018) {
              vec3 n = calcAxisNormal(pm);
              vec3 sunD = normalize(vec3(-0.62, 0.58, -0.52));
              float ndl = max(dot(n, sunD), 0.0);
              vec3 baseC = mix(vec3(0.70, 0.81, 0.93), vec3(1.02, 1.03, 1.05), 0.42 + 0.58 * ndl);
              if (partId < 1.5) {
                float ang = atan(pm.y, pm.z) + t * 0.03;
                float seam = smoothstep(0.96, 0.995, abs(sin(ang * 12.0)));
                baseC *= mix(1.0, 0.90, seam);
                baseC += vec3(0.22, 0.28, 0.36) * pulseEnergy * 0.65;
              } else if (partId < 2.5) {
                float band = smoothstep(0.92, 0.98, abs(sin(pm.x * 1.4)));
                baseC *= mix(1.0, 0.90, band);
                float shX = mod(t * 1.4, 22.0) - 31.0;
                baseC += vec3(0.40, 0.65, 0.98) * exp(-pow((pm.x - shX) * 2.2, 2.0)) * 0.60;
              }
              // Airy high-altitude scatter on the ring so it feels embedded in sky light yet heroically crisp!
              float fog = 1.0 - exp(-max(tm - 10.0, 0.0) * 0.014);
              col = mix(baseC, vec3(0.76, 0.88, 0.99), fog * 0.34);
              hitT = tm;
              break;
            }
            tm += max(dist * 0.88, 0.03);
          }
        }
      }

      // Gossamer sunlit diagonal tension cables
      for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float a0 = -0.32 + fi * 0.24;
        vec3 pA = vec3(-12.2, 6.6 * sin(a0), 6.6 * cos(a0));
        vec3 pB = vec3(-5.4 + fi * 1.32, (R_CYL - 0.5) * sin(a0 + 0.65), (R_CYL - 0.5) * cos(a0 + 0.65));

        vec3 u = rd;
        vec3 v = pB - pA;
        vec3 w = ro - pA;
        float uu = dot(u, u);
        float uv = dot(u, v);
        float vv = dot(v, v);
        float uw = dot(u, w);
        float vw = dot(v, w);
        float denom = uu * vv - uv * uv;
        if (denom > 1e-5) {
          float sc = (uv * vw - vv * uw) / denom;
          float tc = clamp((uu * vw - uv * uw) / denom, 0.0, 1.0);
          if (sc > 2.0 && sc < hitT) {
            float dist = length((ro + rd * sc) - (pA + v * tc));
            float pxW = sc * 0.0021;
            float lineAlpha = (1.0 - smoothstep(pxW * 0.4, pxW * 1.85, dist)) * 0.68;
            if (lineAlpha > 0.01) {
              vec3 cCol = vec3(0.97, 0.99, 1.0);
              col = mix(col, cCol, lineAlpha * (1.0 - tc * 0.42));
            }
          }
        }
      }
    }

    // =========================================================================
    // FOREGROUND OVERLOOK: MODERNIST RIM + DARK VIADUCT + SLEEK 3-CAR MONORAIL
    // =========================================================================
    vec3 compositeForeground(vec3 bg, vec2 uv, float aspect, float pitch, float yaw, float t, float flow, float energy) {
      float pitchSlide = (pitch - 0.40) * 0.78;
      float y = uv.y + pitchSlide;
      if (y > 0.35) return bg;

      float px = (uv.x - 0.5) * aspect - yaw * 0.42;
      vec3 col = bg;

      // Far-left horizontal-striped modernist tower
      if (px < -0.68 && y < 0.215) {
        float stripe = smoothstep(0.38, 0.52, fract(y * 46.0));
        vec3 bCol = mix(vec3(0.24, 0.29, 0.35), vec3(0.76, 0.80, 0.85), stripe);
        float sideSh = smoothstep(-0.73, -0.68, px);
        bCol = mix(bCol, vec3(0.30, 0.36, 0.44), sideSh * 0.65);
        if (y > 0.205) bCol = vec3(0.84, 0.87, 0.90);
        col = bCol;
      }
      // Mid-left cool steel-blue reflective glass building
      if (px > -0.64 && px < -0.42 && y < 0.232) {
        float gx = (px + 0.64) / 0.22;
        float gy = y / 0.232;
        vec3 glass = mix(vec3(0.34, 0.43, 0.54), vec3(0.60, 0.70, 0.80), smoothstep(0.05, 0.95, gy));
        float mullH = 1.0 - smoothstep(0.0, 0.14, fract(y * 36.0));
        float mullV = 1.0 - smoothstep(0.0, 0.10, fract(gx * 6.0));
        glass = mix(glass, vec3(0.22, 0.29, 0.38), max(mullH * 0.32, mullV * 0.22));
        if (gx < 0.10) glass = mix(vec3(0.72, 0.77, 0.82), vec3(0.82, 0.86, 0.90), gy);
        glass += vec3(0.07, 0.09, 0.12) * smoothstep(0.25, 0.85, gx * 0.45 + gy * 0.75);
        col = glass;
      }
      // Low warm-tan & modernist podiums along the viaduct base
      if (px > -0.40 && px < 0.44 && y < 0.122) {
        float bx = fract((px + 0.40) * 3.6);
        vec3 pod = mix(vec3(0.54, 0.51, 0.46), vec3(0.64, 0.61, 0.56), step(0.45, px + 0.40));
        float winRow = step(0.34, fract(y * 36.0)) * step(0.14, bx) * step(bx, 0.86);
        pod = mix(pod, vec3(0.32, 0.39, 0.47), winRow * 0.50);
        col = pod;
      }

      // Bottom-right white cable-stayed bridge pylon & diagonal stay cables
      if (px > 0.44 && y < 0.24) {
        vec2 pBase = vec2(0.76, 0.06);
        vec2 pTop  = vec2(0.63, 0.215);
        vec2 pa = vec2(px, y) - pBase;
        vec2 ba = pTop - pBase;
        float hP = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
        float dMast = length(pa - ba * hP);
        if (dMast < 0.0075) {
          col = mix(vec3(0.90, 0.94, 0.98), vec3(0.66, 0.74, 0.84), smoothstep(0.0, 0.0075, dMast));
        }
        for (int i = 0; i < 5; i++) {
          float fi = float(i);
          vec2 cA = mix(pBase, pTop, 0.40 + fi * 0.13);
          vec2 cB = vec2(0.48 + fi * 0.052, 0.088);
          vec2 ca = vec2(px, y) - cA;
          vec2 cb = cB - cA;
          float hc = clamp(dot(ca, cb) / dot(cb, cb), 0.0, 1.0);
          float dc = length(ca - cb * hc);
          float cAlpha = 1.0 - smoothstep(0.0012, 0.0030, dc);
          col = mix(col, vec3(0.88, 0.92, 0.97), cAlpha * 0.80);
        }
      }

      // Organic clustered olive-pine treeline
      if (y < 0.148 && y > 0.052 && px > -0.52 && px < 0.54) {
        float nTree = fbm(vec2(px * 19.0 + 4.3, 1.2));
        float nFine = vnoise(vec2(px * 58.0, 2.7));
        float canopyH = 0.072 + 0.044 * smoothstep(0.28, 0.78, nTree) + 0.014 * nFine;
        float cluster = smoothstep(0.32, 0.58, vnoise(vec2(px * 7.8 + 1.1, 0.5)));
        float effH = mix(0.055, canopyH, cluster);
        if (y < effH) {
          float leafTex = vnoise(vec2(px * 85.0, y * 115.0));
          float topLit = smoothstep(effH - 0.028, effH, y);
          vec3 tCol = mix(vec3(0.14, 0.23, 0.18), vec3(0.32, 0.46, 0.35), topLit * 0.68 + leafTex * 0.32);
          col = mix(col, tCol, smoothstep(effH, effH - 0.004, y) * 0.94);
        }
      }

      // Sleek 3-Car White-and-Cobalt-Blue Monorail Train
      float railTop = 0.115;
      float railBot = 0.094;
      float trainSpan = aspect + 1.55;
      float trainCenter = mod(t * 0.13 + flow * 0.04 + 0.90, trainSpan) - trainSpan * 0.5;
      float tx = px - trainCenter;
      float ty = y - railTop;

      if (abs(tx) < 0.31 && ty > -0.002 && ty < 0.056) {
        float endDist = abs(tx) - 0.252;
        float roofH = 0.049 - max(endDist, 0.0) * max(endDist, 0.0) * 14.5;
        float botY  = max(endDist - 0.02, 0.0) * 0.32;

        if (ty >= botY && ty <= roofH && abs(tx) < 0.302) {
          float gap = min(abs(tx - 0.100), abs(tx + 0.100));
          if (gap < 0.0042) {
            col = vec3(0.14, 0.18, 0.24);
          } else {
            float bodyShade = smoothstep(0.0, 0.047, ty);
            vec3 hull = mix(vec3(0.76, 0.82, 0.89), vec3(0.95, 0.97, 0.99), bodyShade);

            float blueStripe = smoothstep(0.036, 0.040, ty);
            vec3 roofBlue = mix(vec3(0.30, 0.48, 0.86), vec3(0.44, 0.62, 0.95), smoothstep(0.039, 0.048, ty));
            hull = mix(hull, roofBlue, blueStripe);

            float trimLine = 1.0 - smoothstep(0.001, 0.0028, abs(ty - 0.009));
            hull = mix(hull, vec3(0.34, 0.50, 0.80), trimLine * 0.52);

            float carLocal = fract((tx + 0.300) / 0.200);
            bool isMidCar = abs(tx) < 0.098;
            float inWinY = step(0.015, ty) * step(ty, 0.033);
            float winPattern = 0.0;
            if (isMidCar) {
              float wx = fract(carLocal * 5.0);
              winPattern = step(0.14, wx) * step(wx, 0.86) * step(0.08, carLocal) * step(carLocal, 0.92);
            } else {
              float fromTip = (tx > 0.0) ? (0.302 - tx) : (tx + 0.302);
              float cockpit = step(0.012, fromTip) * step(fromTip, 0.046);
              float passW = step(0.060, fromTip) * step(fromTip, 0.184) * step(0.18, fract(fromTip * 25.0));
              winPattern = max(cockpit, passW);
            }
            if (inWinY * winPattern > 0.5) {
              float glint = smoothstep(0.2, 0.9, fract((tx - ty * 1.4) * 6.0));
              vec3 winCol = mix(vec3(0.22, 0.31, 0.42), vec3(0.54, 0.68, 0.82), 0.34 + 0.44 * glint);
              winCol += vec3(0.08, 0.07, 0.04) * (0.4 + 0.6 * energy);
              hull = winCol;
            }

            float headLight = exp(-length(vec2(tx - 0.296, ty - 0.013) * vec2(85.0, 120.0)));
            float tailLight = exp(-length(vec2(tx + 0.296, ty - 0.013) * vec2(85.0, 120.0)));
            hull += vec3(1.0, 0.95, 0.80) * headLight * 0.85;
            hull += vec3(1.0, 0.28, 0.24) * tailLight * 0.78;
            hull += vec3(0.10, 0.14, 0.20) * energy * 0.55;
            col = hull;
          }
        }
      }

      // Dark-Steel Viaduct & T-Piers
      float pierCell = mod(px + 0.58, 0.76) - 0.38;
      if (y < railBot && y > 0.036 && abs(pierCell) < 0.014) {
        float pierLit = smoothstep(0.014, -0.014, pierCell);
        col = mix(vec3(0.10, 0.13, 0.18), vec3(0.24, 0.29, 0.36), pierLit);
      }
      if (y >= railBot && y <= railTop) {
        float gy = (y - railBot) / (railTop - railBot);
        vec3 rail = mix(vec3(0.09, 0.11, 0.15), vec3(0.18, 0.22, 0.28), smoothstep(0.15, 0.85, gy));
        if (gy > 0.84) rail = vec3(0.36, 0.44, 0.54);
        float trSh = smoothstep(0.31, 0.25, abs(tx));
        rail *= mix(1.0, 0.55, trSh * step(0.65, gy));
        col = rail;
      }

      // Foreground Overlook Road Deck & Concrete Curb
      if (y < 0.050) {
        float ry = y / 0.050;
        vec3 asphalt = mix(vec3(0.23, 0.26, 0.30), vec3(0.40, 0.43, 0.48), smoothstep(0.0, 0.82, ry));
        if (ry > 0.82) {
          asphalt = mix(vec3(0.66, 0.71, 0.76), vec3(0.82, 0.86, 0.90), smoothstep(0.82, 0.96, ry));
        }
        float line = 1.0 - smoothstep(0.015, 0.055, abs(ry - 0.42));
        asphalt = mix(asphalt, vec3(0.64, 0.68, 0.74), line * 0.42);
        col = asphalt;
      }

      return col;
    }

    void main() {
      vec2 uv = vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) / uRes;
      float aspect = uRes.x / max(uRes.y, 1.0);
      vec2 sp = (uv - 0.5) * vec2(aspect, 1.0);

      // Camera positioned cleanly inside open core (r = 25.18 < R_CYL - H_MAX = 25.55)
      float camU = uMouse.x * 0.75 + sin(uTime * 0.22) * 0.05;
      vec3 ro = vec3(camU, -24.42, -6.12);

      // Right-handed basis (+X = RIGHT, +Y = UP, +Z = FORWARD)
      float pitch = uPitch;
      float yaw   = uYaw;
      vec3 fwd = normalize(vec3(
        sin(yaw) * cos(pitch),
        sin(pitch),
        cos(yaw) * cos(pitch)
      ));
      vec3 worldUp = vec3(0.0, 1.0, 0.0);
      vec3 right = normalize(cross(worldUp, fwd));
      vec3 up = cross(fwd, right);

      float fov = 1.14;
      vec3 rd = normalize(fwd * fov + right * sp.x + up * sp.y);

      float e0 = uW0.w;
      float e1 = uW1.w;
      float e2 = uW2.w;
      float totalPulse = clamp(e0 + e1 + e2, 0.0, 1.4);

      float a = dot(rd.yz, rd.yz);
      float b = dot(ro.yz, rd.yz);
      float r0sq = dot(ro.yz, ro.yz);

      vec3 skyBase = mix(vec3(0.64, 0.80, 0.96), vec3(0.86, 0.94, 1.00), smoothstep(-0.2, 0.6, sp.y));
      vec3 col = skyBase;
      float hitT = 180.0;

      if (a > 1e-6) {
        float cG = r0sq - R_CYL * R_CYL;
        float discG = max(b * b - a * cG, 0.0);
        float tGround = (-b + sqrt(discG)) / a;

        float rTop = R_CYL - H_MAX;
        float cT = r0sq - rTop * rTop;
        float discT = max(b * b - a * cT, 0.0);
        float tEnter = max((-b + sqrt(discT)) / a, 0.0);

        // 2. UNIFIED 2-PASS CURVED-SPACE 2D DDA (PASS 0: PRIMARY, PASS 1: EXACT CITY SHADOW)
        bool hitBldg = false;
        vec3 hitLocP = vec3(0.0);
        vec3 hitLocN = vec3(0.0, 0.0, 1.0);
        float hitType = 0.0;
        float hitTone = 0.5;
        float hitHeight = 0.0;
        float hitGU = 0.0;
        float hitGV = 0.0;
        float sh = 1.0;

        vec3 sunVel = normalize(vec3(-0.76, -0.22, 0.61));
        vec3 vCellSun = vec3(sunVel.x / CS_U, sunVel.y / CS_U, sunVel.z);

        for (int pass = 0; pass < 2; pass++) {
          if (uRes.x < 0.0) break;
          if (pass == 1 && hitT >= 62.0) break;

          float tCur = tEnter;
          float sGu = hitGU + vCellSun.x * 0.05;
          float sGv = hitGV + vCellSun.y * 0.05;
          float sH  = (hitBldg ? hitLocP.z : 0.0) + vCellSun.z * 0.05;

          for (int stepIdx = 0; stepIdx < 46; stepIdx++) {
            if (uRes.x < 0.0) break;
            float gu, gv, h, iu, iv, fu, fv, vgu, vgv, vh, dtCell, dtMax;

            if (pass == 0) {
              if (tCur >= tGround - 0.002) break;
              vec3 p = ro + rd * tCur;
              float r = length(p.yz);
              h = R_CYL - r;
              float theta = atan(p.y, p.z + 1e-6) + 1.5707963268;
              gu = p.x / CS_U;
              gv = theta * V_SCALE;

              iu = floor(gu);
              iv = floor(gv);
              fu = gu - iu;
              fv = gv - iv;

              vec3 e_r = vec3(0.0, p.y, p.z) / r;
              vec3 e_v = vec3(0.0, p.z, -p.y) / r;
              vgu = rd.x / CS_U;
              vgv = (dot(rd, e_v) / r) * V_SCALE;
              vh  = -dot(rd, e_r);

              float dtu = (vgu > 1e-5) ? (1.0 - fu) / vgu : ((vgu < -1e-5) ? (-fu) / vgu : 1e5);
              float dtv = (vgv > 1e-5) ? (1.0 - fv) / vgv : ((vgv < -1e-5) ? (-fv) / vgv : 1e5);
              dtCell = min(dtu, dtv);
              dtMax = min(dtCell, tGround - tCur);
            } else {
              if (stepIdx >= 12 || sH >= H_MAX - 0.04) break;
              gu = sGu;
              gv = sGv;
              h  = sH;
              iu = floor(gu);
              iv = floor(gv);
              fu = gu - iu;
              fv = gv - iv;
              vgu = vCellSun.x;
              vgv = vCellSun.y;
              vh  = vCellSun.z;
              float dtu = (vgu > 1e-5) ? (1.0 - fu) / vgu : (-fu) / vgu;
              float dtv = (vgv > 1e-5) ? (1.0 - fv) / vgv : (-fv) / vgv;
              dtCell = min(dtu, dtv);
              dtMax = dtCell;
            }

            vec3 bMin, bMax, cMin, cMax;
            float bType, bTone;
            getCellBuilding(iu, iv, bMin, bMax, cMin, cMax, bType, bTone);

            if (pass == 0 && bType == 3.0) {
              float dtS = dtMax * 0.14;
              for (int ks = 0; ks < 7; ks++) {
                if (uRes.x < 0.0) break;
                float ts = dtS * (float(ks) + 0.5);
                float guS = gu + vgu * ts;
                float gvS = gv + vgv * ts;
                float hS  = h  + vh  * ts;
                float stPart;
                float shSt = stadiumHeight(guS, gvS, stPart);
                if (stPart == 1.0 && hS <= shSt) {
                  hitBldg = true;
                  hitT = tCur + ts;
                  hitGU = guS;
                  hitGV = gvS;
                  hitLocP = vec3(fract(guS), fract(gvS), hS);
                  float ivw2 = mod(gvS, N_V);
                  float vc = (ivw2 < 64.0) ? 38.0 : 102.0;
                  vec2 q = vec2((guS - 5.0) / 2.45, (ivw2 - vc) / 1.48);
                  hitLocN = (hS > shSt - 0.05) ? vec3(0.0, 0.0, 1.0) : normalize(vec3(q.x, q.y, 0.45));
                  hitType = 3.0;
                  hitTone = 0.95;
                  hitHeight = shSt;
                  break;
                }
              }
              if (hitBldg) break;
            } else if (bType > 0.5 && (pass == 0 || bType != 3.0)) {
              float bestDt = 1e6;
              vec3 bestN = vec3(0.0, 0.0, 1.0);
              float bestH = hitHeight;
              float tH; vec3 nH;

              if (intersectBox(vec3(fu, fv, h), vec3(vgu, vgv, vh), bMin, bMax, dtMax, tH, nH)) {
                bestDt = tH;
                bestN = nH;
                bestH = bMax.z;
              }
              if (cMax.z > cMin.z + 1e-4) {
                if (intersectBox(vec3(fu, fv, h), vec3(vgu, vgv, vh), cMin, cMax, dtMax, tH, nH)) {
                  if (tH < bestDt) {
                    bestDt = tH;
                    bestN = nH;
                    bestH = cMax.z;
                  }
                }
              }

              if (bestDt < 1e5) {
                if (pass == 0) {
                  hitBldg = true;
                  hitT = tCur + bestDt;
                  hitGU = gu + vgu * bestDt;
                  hitGV = gv + vgv * bestDt;
                  hitLocP = vec3(fu + vgu * bestDt, fv + vgv * bestDt, h + vh * bestDt);
                  hitLocN = bestN;
                  hitType = bType;
                  hitTone = bTone;
                  hitHeight = bestH;
                } else {
                  sh = 0.0;
                }
                break;
              }
            }

            if (pass == 0) {
              tCur += max(dtCell, 0.004) + 0.0025;
            } else {
              float stepT = max(dtCell, 0.002) + 0.002;
              sGu += vCellSun.x * stepT;
              sGv += vCellSun.y * stepT;
              sH  += vCellSun.z * stepT;
            }
          }

          if (pass == 0 && !hitBldg) {
            hitT = tGround;
            vec3 pG = ro + rd * tGround;
            float thG = atan(pG.y, pG.z + 1e-6) + 1.5707963268;
            hitGU = pG.x / CS_U;
            hitGV = thG * V_SCALE;
            hitLocP = vec3(fract(hitGU), fract(hitGV), 0.0);
          }
        }

        vec3 pHit = ro + rd * hitT;
        float thHit = atan(pHit.y, pHit.z + 1e-6) + 1.5707963268;

        // Interactive solar-mirror light wave sweeping smoothly up the curved colony
        float sunSweep = 0.0;
        if (e0 > 0.001) {
          float wPos = 18.0 + uW0.z * 118.0 - uW0.y * 16.0;
          sunSweep += e0 * exp(-pow((hitGV - wPos) * 0.14, 2.0));
        }
        if (e1 > 0.001) {
          float wPos = 18.0 + uW1.z * 118.0 - uW1.y * 16.0;
          sunSweep += e1 * exp(-pow((hitGV - wPos) * 0.14, 2.0));
        }
        if (e2 > 0.001) {
          float wPos = 18.0 + uW2.z * 118.0 - uW2.y * 16.0;
          sunSweep += e2 * exp(-pow((hitGV - wPos) * 0.14, 2.0));
        }
        sunSweep = clamp(sunSweep, 0.0, 1.2);

        float cShadow = cloudField(pHit.x - 3.2, thHit - 0.07, uTime);
        float effShadow = mix(0.40, 1.0, sh) * (1.0 - cShadow * 0.25);

        if (hitBldg) {
          col = shadeBuilding(hitLocP, hitLocN, hitType, hitTone, hitHeight, effShadow, sunSweep, hitT);
        } else {
          vec3 gCol = shadeCityGround(hitGU, hitGV, hitT, uTime, sunSweep);
          vec3 shadeTint = vec3(0.50, 0.65, 0.84);
          col = mix(gCol * shadeTint, gCol * vec3(1.05, 1.05, 1.03), effShadow);
        }

        // 3. CRISP DEPTH-GRADIENT AERIAL PERSPECTIVE + SELECTIVE UPPER-SKY "光爆" (FAITHFUL TO V1!)
        // Lower 65% of frame stays deep, rich, high-contrast cerulean-slate; ONLY the truly distant
        // upper curving dome & upper-right solar window bloom into airy ice-white sunlight!
        float fogDist = 1.0 - exp(-max(hitT - 17.5, 0.0) * 0.025);
        float topMist = smoothstep(1.62, 2.55, thHit) * 0.34;
        float rightGlare = smoothstep(14.0, 34.0, pHit.x) * 0.22;
        float fogAmt = clamp(fogDist * 0.72 + topMist + rightGlare, 0.0, 0.80);

        // Pure cerulean-periwinkle aerial scatter (never minty cyan!)
        vec3 hazeNear = vec3(0.56, 0.73, 0.94);
        vec3 hazeFar  = vec3(0.79, 0.88, 0.99);
        vec3 hazeCol  = mix(hazeNear, hazeFar, smoothstep(0.90, 2.35, thHit));

        // Concentrated sunlit "光爆" glow ONLY in the upper / upper-right solar window direction
        float sunGlow = smoothstep(0.02, 0.92, sp.x * 0.56 + sp.y * 0.84);
        hazeCol += vec3(0.14, 0.14, 0.15) * sunGlow * smoothstep(0.25, 0.78, fogAmt);
        hazeCol += vec3(0.12, 0.13, 0.15) * sunSweep;

        col = mix(col, hazeCol, fogAmt);

        // 4. TRUE 3D CENTRAL ZERO-G AXIS HUB, SLEEK WHITE DOCKING RING & CABLES
        traceAxisStructure(ro, rd, hitT, uTime, totalPulse, col, hitT);

        // 5. VOLUMETRIC MID-AIR CUMULUS CLOUDS
        for (int cl = 0; cl < 2; cl++) {
          if (uRes.x < 0.0) break;
          float rCloud = (cl == 0) ? 20.6 : 17.8;
          float cC = r0sq - rCloud * rCloud;
          float discC = b * b - a * cC;
          if (discC > 0.0) {
            float tC = (-b + sqrt(discC)) / a;
            if (tC > 2.5 && tC < hitT) {
              vec3 pc = ro + rd * tC;
              float thC = atan(pc.y, pc.z + 1e-6) + 1.5707963268;
              float dens = cloudField(pc.x + float(cl) * 2.4, thC + float(cl) * 0.06, uTime * (1.0 + float(cl) * 0.22));
              float densSun = cloudField(pc.x - 1.2 + float(cl) * 2.4, thC - 0.04 + float(cl) * 0.06, uTime * (1.0 + float(cl) * 0.22));
              float lit = clamp(0.62 + (dens - densSun) * 1.55, 0.25, 1.0);
              vec3 cBase = mix(vec3(0.75, 0.86, 0.97), vec3(1.00, 1.00, 1.00), lit);
              float cAlpha = smoothstep(0.06, 0.72, dens) * ((cl == 0) ? 0.78 : 0.62);
              cAlpha *= smoothstep(6.0, 15.0, tC);
              col = mix(col, cBase, cAlpha);
            }
          }
        }

        // Delicate high-edge solar-window halo (strictly upper-right corner & click sweep — never washes bottom!)
        float cornerGlow = smoothstep(0.32, 0.98, sp.x * 0.50 + sp.y * 0.86) * smoothstep(0.35, 0.92, uv.y);
        col += vec3(0.84, 0.91, 1.00) * (cornerGlow * 0.075 + 0.05 * sunSweep * smoothstep(0.0, 0.6, uv.y));
      }

      // 6. FOREGROUND OVERLOOK + GLIDING 3-CAR MONORAIL
      col = compositeForeground(col, uv, aspect, pitch, yaw, uTime, uFlow, totalPulse);

      col = pow(max(col, vec3(0.0)), vec3(0.96));
      float _uKeep = (uEnergy) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
    }
