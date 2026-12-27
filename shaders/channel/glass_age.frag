#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uAlternate;
uniform sampler2D uAtlas;
out vec4 outColor;

// Two 3.6:1 plates above two half-scale direct light masks. Clamp to
// the centre of the outer texels in the smaller of the two atlases.
vec3 tile(vec2 uv, vec2 origin, vec2 size) {
  vec2 pixel = clamp(uv * size, vec2(.5), size - .5);
  return texture(uAtlas, (origin + pixel) / vec2(3240.,2250.)).rgb;
}

float glow(vec2 d, vec2 radius) {
  float v = max(0., 1. - length(d / radius));
  return v*v;
}

vec3 reflection(vec2 p, float t) {
  float phase = .5 + .5*cos(.309*t - .44);
  float power = .26 + .74*phase*phase*phase*phase;
  float x = 84. + 16.*sin(.139*t);
  vec2 d = p - vec2(x, 565.3 + 2.2*sin(.23*t));
  vec3 light = vec3(.72,.89,.98)*.43*glow(d,vec2(72.,67.));
  light += vec3(.83,.96,1.)*(.60*glow(d,vec2(76.,2.2)) + .79*glow(d,vec2(2.3,51.)));
  light += vec3(.97,.99,1.)*(.83*glow(d,vec2(14.,11.)) + glow(d,vec2(3.,5.)));
  // A single specular highlight reflected in the shallows, table and floor.
  light += vec3(1.,.95,.8)*.48*glow(p-vec2(x+4.,699.),vec2(17.,5.));
  light += vec3(.57,.79,.96)*.42*glow(p-vec2(x+3.,831.),vec2(32.,4.));
  light += vec3(.41,.76,1.)*.102*glow(p-vec2(x+62.,959.),vec2(54.,41.));
  return light*power;
}

vec3 curtain(vec2 p, float t) {
  float x = -220. - 100.*cos(.114*t);
  float shine = glow(p-vec2(x,618.-(x+255.)*.288),vec2(74.,51.));
  return vec3(1.,.90,.80)*shine*(.0945+.0465*cos(.26*t+.36));
}

void main() {
  vec2 uv = uLens.xy + (FlutterFragCoord().xy / uRes - .5)*uLens.zw;
  vec2 p = (uv - vec2(.5,0.))*vec2(3600.,1000.);
  float t = uTime;
  vec3 rgb = tile(uv,vec2(0.,900.*uAlternate),vec2(3240.,900.));
  float sun = tile(uv,vec2(1620.*uAlternate,1800.),vec2(1620.,450.)).r;
  float a = .5-.5*cos(.171*t);
  float shade = .015 + .176*a*a + .028*(1.-cos(.31*t));
  rgb = mix(rgb,vec3(6.,21.,36.)/255.,sun*shade);

  vec3 light = vec3(0.);
  if (uAlternate < .5) {
    if (p.y>495. && p.x>-15. && p.x<220.) light = reflection(p,t);
    if (abs(p.y-724.)<15.) {
      light += vec3(1.,.95,.81)*glow(p-vec2(-362.,724.),vec2(111.,15.))*(.04+.039*cos(t*.23));
    }
  } else {
    if (p.x<0. && p.y>500. && p.y<730.) light = curtain(p,t);
    if (p.y>824.) light += vec3(.98,.90,.77)*glow(p-vec2(548.,900.),vec2(294.,76.))*(.035+.033*sin(t*.14));
  }
  outColor = vec4(rgb + (1.-rgb)*min(light,vec3(1.)),1.);
}
