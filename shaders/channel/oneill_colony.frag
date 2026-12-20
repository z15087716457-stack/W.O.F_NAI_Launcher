#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uNight;
uniform sampler2D uAtlas;
out vec4 fragColor;

// Two 2240 x 800 views, then two 1568 x 560 cloud fields. The remaining
// strip holds the train, navigation lights and banked air traffic.
const vec2 atlas = vec2(2240.,2752.);
vec4 plate(vec2 p) {
  vec2 xy = clamp((p+vec2(.2,0.))*vec2(1600.,800.), vec2(.5), vec2(2239.5,799.5));
  vec4 layer = texture(uAtlas,(xy+vec2(0.,800.*uNight))/atlas);
  // The source alpha classifies foreground, water, station and far land.
  return vec4(layer.rgb/max(.18,layer.a),layer.a);
}
vec4 cloud(vec2 p) {
  vec2 xy = clamp((p+vec2(.2,0.))*vec2(1120.,560.), vec2(.5), vec2(1567.5,559.5));
  return texture(uAtlas,(xy+vec2(0.,1600.+560.*uNight))/atlas);
}
float hash(vec2 p) {
  vec3 p3 = fract(p.xyx*vec3(.1771,.213,.1933));
  p3 += dot(p3,p3.yzx+31.34);
  return fract((p3.x+p3.y)*p3.z);
}
float gauss(vec2 d,float f) { return exp(-dot(d,d)*f); }
float wave(vec2 p) {
  return sin(p.x+1.237*uTime)*sin(1.138*p.y+2.072*uTime)
       + .68*cos(1.311*p.x+p.y+1.832*uTime);
}

// Invert the projected rail curve z = 98 - .64s - .00039s². Each car
// follows the same line in metres, including foreshortening on the bend.
vec3 train(vec2 p,vec3 color) {
  float x = (p.x-.5)/.488;
  const float c = .977822;
  const float s = .209438;
  float b = 1.+.64*c*x;
  float d = x*(98.*c-28.*s);
  float rail = 2.*d/(b+sqrt(b*b+.00156*c*x*d));
  // Repeat trains in track space so the tail can leave a wide viewport
  // while the next train enters at the original 17 m/s, 24 s headway.
  float along = mod(rail+130.+17.*mod(uTime,24.)+2.,408.)-2.;
  float z = 98.-.64*rail-.00039*rail*rail;
  float q = (.5-p.y)/.976;
  float height = 28.+z*(q*c+s)/(c-q*s);
  vec2 xy = vec2(9.+6.*along,47.-6.*height);
  if(xy.x<.5 || xy.x>639.5 || xy.y<.5 || xy.y>62.) return color;
  vec4 car = texture(uAtlas,(vec2(1600.)+xy)/atlas);
  return color*(1.-car.a)+car.rgb;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 p = uLens.xy+(frag/uRes-.5)*uLens.zw;
  vec4 base = plate(p);
  float t = uTime;
  vec2 sun = (p-mix(vec2(.245,.212),vec2(.116,.55),uNight))*vec2(1.,.5);
  float light = .65+.2*cos(.41*t)+.11*sin(.94*t)+.04*cos(1.83*t);

  // Two overlapping wind cycles keep the cloud front moving through the loop.
  vec2 slant = vec2(p.x-.5,p.y*.5-.25);
  vec2 wind = mix(vec2(.78,-.58),vec2(.61,.79),uNight)
            + vec2(-.56,.22)*slant.yx+vec2(-.42,1.41)*slant.xx;
  vec2 air = p+.0018*vec2(sin(17.*p.y+.08*t)+cos(49.*p.y-25.*p.x-.13*t),
                          sin(33.*p.x-11.*p.y+.15*t)+cos(13.*p.x+.125*t));
  vec2 v = wind*(.033+.012*uNight);
  float phase = fract(t*(.017+.004*uNight));
  vec4 vapor = mix(cloud(air-(phase-.5)*v),cloud(air-(fract(phase+.5)-.5)*v),
                   .5+.5*cos(6.283185*phase));
  float shade = cloud(p+vec2(.067,.131)-v*sin(t*.077)).a;
  vec3 c = base.rgb*(1.+step(.85,base.a)*(.006-.134*shade)*(1.-smoothstep(.68,.91,base.r)));
  if(uNight<.5) {
    float river = 1.-smoothstep(.05,.18,abs(base.a-.46));
    if(river>.02) {
      vec2 q = vec2(p.x*392.,p.y*1160.);
      float chop = wave(q)+.74*wave(q*1.832);
      c = mix(c,plate(p+vec2(.00061,.0016)*chop).rgb,.21*river);
      c += vec3(.57,.524,.42)*(.043*chop+.64*smoothstep(1.72,2.67,chop))
         * river*(.15+gauss(p-vec2(.39,.9),69.));
    }
    float a = p.y+1.11*p.x;
    float beam = smoothstep(.15,.95,.67*sin(a*26.+sin(.133*t))+.33*cos(a*65.-.23*t));
    c += vec3(.031,.021,.006)*beam*gauss(sun,9.);
    if(p.y>.77 && p.x<.66) c=train(p,c);
  } else {
    float n = hash(floor(p*vec2(1512.,756.)));
    float windows = smoothstep(.4,.78,max(c.r,c.b))*(1.-smoothstep(.25,.48,base.a));
    c += vec3(.087,.065,.036)*windows*sin(t*(.34+1.4*n)+n*13.)*step(.4,n);
  }
  c += smoothstep(.5,.71,base.a)*(vapor.rgb-c*vapor.a);

  vec3 warm = vec3(1.,.628,.22);
  c += warm*(light-.62)*(.019+.092*gauss(sun,142.));
  c += warm*gauss(sun*vec2(1.2,38.),34.)*.053*light;
  if(uNight<.5) {
    float flash = .5+.5*cos(6.28318*(t*.164+dot(p-vec2(.3403,.24075),vec2(.69,1.))));
    float spine = 1.-smoothstep(.03,.124,abs(base.a-.738));
    c += vec3(.105,.085,.061)*spine*pow(flash,11.);
  } else {
    float x = abs(p.y+2.4086*p.x-1.3826);
    float pulse = pow(.5+.5*cos((p.x+.053*t)*23.),10.);
    c += vec3(.33,.59,.79)*(.19+.65*pulse)*exp(-68.*x);
  }
  c += .010*(hash(floor(frag))-.5);
  fragColor = vec4(max(c-.32*max(c-.72,0.),0.),1.);
}
