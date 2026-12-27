#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform sampler2D uAtlas;
out vec4 outColor;

// Both quality tiers share this layout. Top two thirds are the baked city.
// The lower half-width tiles hold water visibility and premultiplied cloud data.
vec3 tile(vec2 pos, vec2 offset, vec2 size) {
  vec2 pixel = clamp(pos * size, vec2(.5), size - .5);
  return texture(uAtlas, (offset + pixel) / vec2(3240., 1350.)).rgb;
}

float softSpot(vec2 p, vec2 center, vec2 size) {
  float d = length((p - center) / size);
  return 1.0 - smoothstep(0., 1., d);
}

float hash(vec2 xy) {
  vec3 p = fract(vec3(xy.xyx) * vec3(.1031, .1030, .0973));
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

// Ray-plane intersection, inverse of _NorthCoast.project. The water tile hides
// the ferries and their wakes behind bridges and the elevated waterfront.
vec3 canal(vec3 color, vec2 p, float t) {
  vec2 ray = (p - vec2(1250.,471.)) / 2170.;
  vec2 tilt = normalize(vec2(.95,.312));
  float z = 4670. / (tilt.y + ray.y * tilt.x);
  vec2 sea = z * vec2(ray.x, tilt.x - ray.y * tilt.y) - vec2(0.,23000.);
  vec2 cell = floor(p * vec2(.46,.83));
  float phase = hash(cell);
  float wave = sin(t * (1.55 + phase) + phase * 81.);
  float glint = smoothstep(.963,1.,wave) * smoothstep(.977,.997,hash(cell.yx+17.));
  color += vec3(.15,.16,.17) * glint + vec3(.008,.014,.02) *
    sin(.026*sea.y + .004*sea.x - t*.84 + .71*phase);
  vec2 v = sea - vec2(4250., -11060.);
  float r = length(v);
  if (abs(r - 2798.) > 165. || v.y > 500.) return color;

  // Five vessels at equal angular spacing. Only the nearest sector can affect this pixel.
  const float stepAngle = 1.2566370614;
  float index = (atan(v.y, v.x) - (3.57 + mod(t*.0051, 6.283185307))) / stepAngle;
  float boat = floor(index+.5);
  float id = mod(boat,5.);
  float size = .86+.09*id;
  float astern = (boat-index)*stepAngle*r/size;
  float across = (r - 2750. - id*24.)/size;
  float a = abs(across);
  if (astern< -6. || astern>303. || a>54.) return color;
  float f = clamp((astern-36.)/257.,0.,1.);
  float edge = 4. + f*(34.+2.*sin(t*1.8+f*15.));
  float wash = (1.-f)*smoothstep(25.,51.,astern);
  float trail = 1.-smoothstep(.5,5.2,abs(a-edge));
  float foam = 1.-smoothstep(0.,10.+24.*f,a);
  color = mix(color,vec3(.83,.95,.95), wash*(.41*foam+(.44+.18*phase)*trail));
  float bow = 1.-smoothstep(.88,1.12,max(a/(3.+6.*smoothstep(0.,14.,astern)),abs(astern-24.)/25.));
  color=mix(color,vec3(1.,.97,.88),bow);
  float cabin = (1.-smoothstep(3.,6.,a))*(1.-smoothstep(10.,14.,abs(astern-26.)));
  return mix(color, vec3(.22,.44,.51), cabin);
}

void main() {
  vec2 st = uLens.xy + (FlutterFragCoord().xy/uRes-.5)*uLens.zw;
  vec2 p = vec2(st.x * 3600. - 550., st.y*1000.);
  float t = uTime;
  vec3 rgb = tile(st,vec2(0.),vec2(3240.,900.));
  float water = tile(st,vec2(0.,900.),vec2(1620.,450.)).r;
  if (water>.045) {
    rgb = mix(rgb,canal(rgb,p,t),smoothstep(.045,.56,water));
  }
  vec3 shade = vec3(.075,.18,.30);
  float first = softSpot(p,vec2(586.+481.*sin(t*.039-1.),608.+31.*sin(t*.033)),vec2(888.,370.));
  float second = softSpot(p,vec2(2080.+324.*sin(t*.053+1.6),513.-167.*sin(t*.02)),vec2(434.,273.));
  rgb = mix(rgb,shade,.19*first+.118*second);
  vec3 gold = vec3(1.,.929,.728);
  rgb=mix(rgb,gold,(.075+.028*sin(t*.061))*softSpot(p,vec2(1112.+429.*cos(.065*t+.037),267.),vec2(376.,212.)));
  float flash = pow(.5+.5*cos(t*.263),5.);
  vec2 tower = vec2(1344.5,94.5);
  rgb = mix(rgb,gold,flash*(.34*softSpot(p,tower,vec2(25.,21.))+.65*softSpot(p,tower,vec2(5.))));
  vec2 drift = vec2(103.*sin(.021*t-.17)+38.*sin(.046*t+.31),11.*sin(t*.036));
  vec2 uv = ((p-vec2(1250.,-16.)-drift)/vec2(3600.,1044.))+vec2(.5,0.);
  vec3 cloud = tile(uv,vec2(1620.,900.),vec2(1620.,450.));
  float warmth = cloud.b - .5*cloud.r;
  vec3 mist = cloud.g + vec3(-.034,0.,.039)*cloud.r + vec3(.20,0.,-.20)*warmth;
  rgb += .953*(mist-rgb*cloud.r);
  float light = softSpot(p,vec2(56.,28.),vec2(904.,455.));
  rgb=mix(rgb,gold,(.33+.047*sin(t*.041))*light);
  outColor=vec4(clamp(rgb,0.,1.),1.);
}
