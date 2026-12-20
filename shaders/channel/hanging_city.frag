#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform vec2 uMouse;
uniform sampler2D uAtlas;
out vec4 fragColor;

// The original 2:1 camera has a quarter frame of overscan on either side.
// The atmospheric and foreground layers contain premultiplied colour.
const vec2 atlas = vec2(2400., 1312.);
const float horizon = .775;

float bell(float x) { return exp(-x*x); }
float grain(vec2 p) {
  vec3 q = fract(p.xyx * vec3(.1241, .1331, .1422));
  q += dot(q, q.yzx + 42.73);
  return fract((q.x + q.y) * q.z);
}
float pulse(float t) {
  float f = fract(.091*t + .849);
  return bell((f-.205)*9.) + .51*bell((f-.437)*16.) + .07*sin(.41*t);
}
vec4 wind(vec2 q) {
  // A one-texel gutter gives the periodic field a continuous bilinear seam.
  vec4 v = texture(uAtlas, (vec2(1552.,1008.) + fract(q)*256.)/atlas);
  return vec4(v.rgb / max(v.a,.48), 2.*v.a-1.);
}
vec4 mist(vec2 p) {
  vec2 q = (p + vec2(.25,0.))*vec2(1024.,512.);
  return texture(uAtlas, (vec2(0.,800.) + clamp(q,vec2(.5),vec2(1535.5,511.5)))/atlas);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uRes;
  vec2 p = uLens.xy + (uv-.5)*uLens.zw;
  vec2 pan = uMouse * vec2(.010,.008);
  float t = uTime;
  float x = p.x - .574;
  float y = p.y;
  float arc = bell((y-.341)*4.1) * bell(4.*x);
  float breath = .54*sin(.264*t-.7) + .3*cos(.17*t+1.) + .16*sin(.795*t);
  float beat = pulse(t);
  float travel = pulse(t + 3.*y - 4.5*abs(x));

  // The twin fronts open slightly at the rift. Anchor the feet to the plain.
  float suspended = 1.-smoothstep(horizon-.24,horizon,y);
  vec2 v = p;
  v.y += suspended * (.0041*breath - .00096*beat);
  v.x += .0032*tanh(42.*x)*arc*breath;
  float flex = bell((y-.629)*9.) * bell(x*3.1);
  v.x += flex * (.0036*sin(16.*y-.425*t+5.*x) + .0027*sin(44.*x-13.*y+.59*t));
  // A shallow contraction rolls out under the cables, fading at the horizon.
  float ground = smoothstep(horizon,horizon+.045,y);
  float roll = ground * sin(33.*(y-horizon) + 1.3*sin(13.*x) - .91*t);
  v.y += .00145*roll;
  vec2 q = (v + vec2(.25,0.))*vec2(1600.,800.);
  vec3 c = texture(uAtlas, clamp(q,vec2(.5),vec2(2399.5,799.5))/atlas).rgb;
  c *= 1. + .035*roll;
  c += vec3(.071,.018,.012) * ground * bell((x+.078)*3.7) * pulse(t-7.*(y-horizon));
  float red = smoothstep(.025,.152,c.r-c.b)*suspended;
  c *= 1.+red*((travel-.35)*.193+.05*breath);
  c += vec3(1.,.128,.037)*(.202*arc*(beat-.19)+.12*travel*(.08+arc)*red);
  float bleed = bell(x*47.) * bell((y-.33)*4.6);
  c += bleed*vec3(.23,.055,.002)*(.16+.99*beat+.48*breath);
  float vein = wind(vec2(11.*v.x+v.y*.34, .36*v.y+.027*t)).w;
  c += vec3(.213,.027,.012)*red*travel*smoothstep(.46,.78,vein);
  float glow = pow(max(0.,c.g-.36),2.)*red*(1.-smoothstep(.28,.58,c.b));
  c += vec3(.66,.47,.24)*glow*sin(t*.61+34.*v.x+16.*v.y);

  // Two advected samples crossfade out of phase so the banks never jump.
  vec2 air = v-pan*.26;
  vec4 gust = wind(air*vec2(1.64,1.09)+t*vec2(-.0058,.0082))-.5;
  air += gust.zw*vec2(.019,.024) + .0015*gust.xy;
  air += vec2(.012*sin(.185*t+v.y*7.), .008*cos(.118*t+v.x*9.));
  float f = fract(t*.036+.12);
  vec2 drift = vec2(.107,-.009);
  vec4 cloud = mix(mist(air-drift*(f-.5)), mist(air-drift*(fract(f+.5)-.5)), .5+.5*cos(6.283185*f));
  cloud.rgb *= vec3(.886,.923,.991) + vec3(.57,.24,.16)*beat*arc;
  c = c*(1.-cloud.a) + cloud.rgb;
  float rain = wind(vec2(3.9*v.x,.31*v.y)+vec2(.008,.026)*t).a;
  float fog = bell((y-horizon+.021+.018*gust.z)*24.);
  vec3 haze = mix(vec3(.57,.58,.66),vec3(1.,.82,.71),bell((x+.22)*3.1));
  c = mix(c,haze,clamp(.091+.28*gust.a+.25*rain,0.,1.)*fog);
  c += vec3(.034,.028,.017)*beat*bell((x+.022)*9.)*smoothstep(horizon-.08,horizon+.015,y);

  // Only the cropped power line needs a second, faster parallax plane.
  vec2 fg = p+pan*vec2(.65,.37);
  vec2 pos = fg*vec2(1600.,800.) - vec2(160.,560.);
  if (pos.y > 0. && pos.y < 192. && pos.x > 0. && pos.x < 864.) {
    vec4 tower = texture(uAtlas, (vec2(1536.,800.) + clamp(pos,vec2(.5),vec2(863.5,191.5)))/atlas);
    float fibers = smoothstep(.038,.21,tower.r-tower.b);
    float sap = wind(vec2(fg.x*14.+fg.y,fg.y*.65+t*.107)).a;
    tower.rgb += (.05+.87*pulse(t+3.4*y-1.71))*vec3(.312,.036,.009)*fibers*(.14+.87*smoothstep(.30,.69,sap));
    c = c*(1.-tower.a)+tower.rgb;
    float flash = fract(t/5.8+.949);
    float lamp = bell((flash-.154)*13.) + .28*bell((flash-.269)*35.);
    float r = length(fg*vec2(2000.,1000.)-vec2(416.5,771.5));
    c += lamp*vec3(1.,.16,.045)*(bell(.4*r)+.31*bell(.099*r));
  }
  c += vec3(.037,.014,.016)*fog*rain;
  c += vec3(.029,.005,.009)*bell((y-horizon-.052)*20.)*bell((x+.11)*10.)*travel;
  c *= vec3(1.04,.983,.984)*(.99-.099*pow(2.*abs(uv.y-.5),4.));
  c += vec3(.024,.029,.037)*(grain(FlutterFragCoord().xy)-.5);
  fragColor = vec4(clamp(c,0.,1.),1.);
}
