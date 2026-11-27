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
float sdBox(vec3 p, vec3 b){ vec3 q=abs(p)-b; return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0); }

float mapRoom(vec3 p){
  float floorCeil = min(p.y + 1.35, 1.55 - p.y);
  vec2 cell = floor((p.xz + 3.0) / 6.0);
  vec3 q = p;
  q.xz = mod(p.xz + 3.0, 6.0) - 3.0;

  float rnd = hash(cell);
  float pil = sdBox(vec3(abs(q.x) - 2.35, p.y, abs(q.z) - 2.35), vec3(0.45, 2.0, 0.45));
  float part1 = sdBox(vec3(q.x - (rnd > 0.5 ? 2.15 : -2.15), p.y, q.z - 0.35), vec3(0.18, 2.0, 1.60));
  float part2 = sdBox(vec3(q.x - (rnd > 0.5 ? -1.95 : 1.95), p.y, q.z + 1.45), vec3(1.12, 2.0, 0.18));
  float lintel = sdBox(vec3(q.x, p.y - 1.36, q.z - 2.4), vec3(2.8, 0.22, 0.22));
  return min(floorCeil, min(min(pil, lintel), min(part1, part2)));
}

vec3 calcNorm(vec3 p){
  vec2 e = vec2(0.006, 0.0);
  return normalize(vec3(
    mapRoom(p+e.xyy)-mapRoom(p-e.xyy),
    mapRoom(p+e.yxy)-mapRoom(p-e.yxy),
    mapRoom(p+e.yyx)-mapRoom(p-e.yyx)
  ));
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  float bobY = sin(t * 1.4) * 0.020;
  float bobX = cos(t * 0.7) * 0.016;
  vec3 ro = vec3(bobX + uMouse.x * 0.32, 0.04 + bobY, t * 0.46 - uScroll * 1.2);
  vec3 rd = normalize(vec3(p.x, p.y, 1.24));
  float yaw = uMouse.x * 0.28;
  float pitch = -uMouse.y * 0.18;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  float naturalBuzz = 1.0 - 0.20 * step(0.965, hash(vec2(floor(t * 14.0), 3.1)));
  float surge = (uPulse < 0.72) ? (0.12 + 0.88 * step(0.52, sin(uPulse * 46.0) * 0.5 + 0.5) * smoothstep(0.12, 0.72, uPulse)) : 1.0;
  float lampPower = naturalBuzz * surge;

  vec2 cursorP = vec2(uMouse.x, -uMouse.y) * 0.5 * (uRes / min(uRes.x, uRes.y));
  float flashDist = length(p - cursorP);
  float flashBeam = exp(-flashDist * flashDist * 5.0) * 1.20 + exp(-flashDist * flashDist * 19.0) * 0.58;

  float dist = 0.0;
  bool hit = false;
  vec3 pos = ro;
  for(int i=0; i<86; i++){
    pos = ro + rd * dist;
    float d = mapRoom(pos);
    if(d < 0.005){ hit = true; break; }
    dist += d * 0.86;
    if(dist > 28.0) break;
  }

  vec3 col = vec3(0.28, 0.23, 0.10) * (0.28 + 0.72 * lampPower);

  if(hit){
    vec3 n = calcNorm(pos);
    float ao = clamp((mapRoom(pos + n * 0.26) / 0.26) * 0.70 + 0.30, 0.16, 1.0);
    vec2 qxz = mod(pos.xz + 3.0, 6.0) - 3.0;

    bool isCeil = n.y < -0.7;
    bool isFloor = n.y > 0.7;
    float lightPanel = 0.0;
    if(isCeil){
      vec2 cg = abs(fract(pos.xz * 0.90) - 0.5);
      float ceilGrid = 1.0 - smoothstep(0.46, 0.492, max(cg.x, cg.y)) * 0.40;
      float inLamp = step(abs(qxz.x), 0.52) * step(abs(qxz.y), 1.08);
      lightPanel = inLamp;
      col = vec3(0.72, 0.67, 0.44) * ceilGrid * 0.58;
    } else if(isFloor){
      float carp = 0.78 + 0.22 * noise(pos.xz * 20.0);
      float stains = 0.86 + 0.14 * noise(pos.xz * 1.8);
      col = vec3(0.48, 0.40, 0.20) * carp * stains;
    } else {
      float wallU = abs(n.x) > 0.5 ? pos.z : pos.x;
      float stripe = 0.89 + 0.11 * sin(wallU * 26.0);
      float arrowPat = 0.93 + 0.07 * sin(wallU * 13.0 + abs(fract(pos.y * 2.8) - 0.5) * 14.0);
      float damp = 1.0 - 0.38 * smoothstep(-0.68, -1.35, pos.y) * (0.6 + 0.4 * noise(vec2(wallU * 2.5, pos.y * 3.0)));
      float baseboard = smoothstep(-1.18, -1.24, pos.y);
      vec3 wallpaper = vec3(0.88, 0.76, 0.38) * stripe * arrowPat * damp;
      col = mix(wallpaper, vec3(0.26, 0.20, 0.10), baseboard);
    }

    float lampGlow = exp(-dot(qxz, qxz) * 0.21) * lampPower;
    float flashFalloff = exp(-dist * 0.078) * flashBeam;
    vec3 ambient = vec3(0.96, 0.90, 0.54) * (0.18 + 0.74 * lampGlow) * ao;
    vec3 torch   = vec3(0.96, 0.99, 1.00) * flashFalloff * (0.68 + 0.32 * max(dot(n, -rd), 0.0));

    col = col * (ambient + torch);
    col += vec3(1.0, 0.98, 0.84) * lightPanel * lampPower * 1.48;

    // 远角静默暗影：手电直照瞬间消散！
    float entityZ = floor(ro.z / 12.0 + 1.0) * 12.0 + 3.0;
    float dz = entityZ - ro.z;
    if(dz > 3.5 && dz < 16.5 && dist > dz && rd.z > 0.2){
      vec3 ep = ro + rd * (dz / rd.z);
      float ex = ep.x - 1.10;
      float ey = ep.y + 0.25;
      float lookAway = smoothstep(0.16, 0.40, flashDist);
      float body = smoothstep(0.24, 0.08, length(vec2(ex, ey * 0.27)));
      float head = smoothstep(0.14, 0.05, length(vec2(ex, ep.y - 0.68)));
      float sil = clamp(body + head, 0.0, 1.0) * lookAway * exp(-dz * 0.065);
      col = mix(col, vec3(0.01, 0.01, 0.012), sil * 0.92);
    }

    float fog = 1.0 - exp(-dist * 0.072);
    vec3 fogCol = vec3(0.34, 0.28, 0.12) * (0.28 + 0.72 * lampPower);
    col = mix(col, fogCol, fog);
  }

  float _uKeep = (uPulsePos.x) * 0.0;
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0 + _uKeep);
}
