#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uSalon;
uniform sampler2D uAtlas;
out vec4 fragColor;

// Logical atlas coordinates. Both resolutions contain the same two plates,
// RGB masks (sand, sunlight, depth or light shafts), tiled noise and sky.
const vec2 atlas = vec2(1920., 2560.);
vec3 plate(vec2 uv) {
  vec2 p = clamp(uv * vec2(1920., 960.), vec2(.5), vec2(1919.5, 959.5));
  return texture(uAtlas, (p + vec2(0., uSalon * 960.)) / atlas).rgb;
}
vec3 maskAt(vec2 uv) {
  vec2 p = clamp(uv * vec2(768., 384.), vec2(.5), vec2(767.5, 383.5));
  return texture(uAtlas, (p + vec2(uSalon * 768., 1920.)) / atlas).rgb;
}
float field(vec2 p) {
  return texture(uAtlas, (vec2(1537.5, 1921.5) + 256. * fract(p / 256.)) / atlas).r;
}
float clouds(vec2 uv) {
  vec2 p = clamp(uv * vec2(656., 256.), vec2(.5), vec2(655.5, 255.5));
  return texture(uAtlas, (p + vec2(0., 2304.)) / atlas).r;
}

float cloud(vec2 p){return field(p)*.64+field(p*2.04)*.25+field(p*4.32)*.11;}
float bell(float x){return exp(-x*x);}
float gust(vec2 p){return smoothstep(.34,.75,cloud(p));}
void main(){
  vec2 p=uLens.xy+(FlutterFragCoord().xy/uRes-.5)*uLens.zw;
  vec3 map=maskAt(p);
  float t=uTime;
  vec2 q=p;
  vec3 c;
  float weather=cloud(vec2(p.x*2.8-.062*t,p.y*2.47+.017*t)+vec2(11.5,67.21));
  float breeze=sin(.651*t+3.42*p.x+.57*sin(t*.79-2.*p.y));
  if(uSalon<.5){
    // Restrict heat shimmer to the distant wrecks and keep the rigging sharp.
    float sand=smoothstep(.13,.89,map.r);
    float sky=smoothstep(.839,.974,map.b);
    float air=smoothstep(.11,.41,map.b)*(1.-sky)*bell((p.y-.61)/.084);
    vec2 heat=p*vec2(61.,157.)+vec2(-t*.54,t*1.32);
    float mirage=field(heat)+field(heat*2.02)*.33-.665;
    q.y+=mirage*.00284*air;
    c=plate(q);
    if(sky>.05&&(p.x<.214||p.x>.845)){
      vec2 src=vec2(.088+p.x*.843,.126+p.y*1.28);
      vec2 offset=vec2(.045*sin(.122*t),.004*sin(t*.28));
      float current=clouds(src-offset);
      vec3 skyCol=mix(vec3(.014,.139,.349),vec3(.258,.643,.837),smoothstep(-.17,.498,p.y+.05*p.x));
      skyCol=mix(skyCol,vec3(.922,.894,.78),smoothstep(.368,.618,p.y));
      float amount=smoothstep(.267,.975,current)*.61*(1.-smoothstep(.47,.64,p.y));
      skyCol=mix(skyCol,vec3(.941,.949,.93),amount);
      skyCol+=vec3(.149,.114,.047)*bell((p.x-1.04)/.4)*(.3+p.y);
      skyCol+=(weather-.5)*.051;
      vec2 pos=p-vec2(.5,.45);
      skyCol*=1.-.166*smoothstep(.06,.47,dot(pos,pos));
      skyCol=(skyCol-.443)*1.102+.44;
      skyCol+=vec3(.017,.025,.039)*pow(1.-min(.99,skyCol.g),3.);
      float horizon=max(1.-smoothstep(.13,.214,p.x),smoothstep(.845,.925,p.x));
      c=mix(c,skyCol,sky*horizon*(1.-smoothstep(.422,.59,p.y)));
    }
    float passing=1.-smoothstep(.27,.68,weather);
    c*=1.-.136*passing*(1.-sky)*(.33+.67*map.g);
    float mist=cloud(vec2(p.x*7.-t*.68,p.y*32.+p.x*3.6));
    float breezeLine=bell((p.y-.674-.023*sin(7.*p.x-t*.7))/.036);
    float blow=smoothstep(.26,.87,mist)*(.64+.31*breeze);
    c=mix(c,vec3(1.,.82,.559),blow*(.304*breezeLine+.167*air));
    if(sand>.005){
      vec2 coord=vec2(13.*p.x-1.68*t,130.*p.y+2.88*sin(p.x*11.+p.y*4.)+.57*sin(p.x*34.));
      float lines=pow(cloud(coord),3.);
      float plume=lines*(.281+.26*breeze)*gust(coord*.16+vec2(0.,-t*.44));
      c=mix(c,vec3(1.,.86,.536),sand*(blow*.15+plume));
    }
    c+=vec3(.075,.053,.023)*bell((p.x-.125)/.24)*bell((p.y-.486)/.309)*(.77+.45*breeze);
  }else{
    c=plate(p);
    float sun=clamp(map.g*.63+map.b*.49,0.,1.);
    // Light shifts through the window arches without moving the room.
    float vein=p.y-.557*p.x;
    float shift=.008*sin(t*.416)+.0029*sin(.66*t);
    float stripe=bell((vein+.054+shift)/.107)+.5*bell((vein-.119-shift)/.028)+.73*bell((vein-.17+shift)/.055);
    float rays=cloud(vec2(p.x*4.13-t*.12,vein*78.+t*.19));
    float intensity=.52+.36*sin(t*.377)+.11*cos(t*1.03);
    c*=1.-(.106+.05*sin(t*.395))*(.29+.59*weather)*(.42+.73*sun);
    c+=vec3(1.,.792,.434)*(.049*stripe*intensity*(.32+rays)+.046*map.b*rays)*bell((p.x-.262)/.431);
    c+=vec3(1.,.828,.559)*bell((p.x-.061)/.18)*bell((p.y-.33)/.346)*(.054+.064*intensity);
    c*=.979+.051*intensity;
    c=1.-max(vec3(0.),1.-min(c,.883)-.117*(1.-exp(-max(vec3(0.),c-.883)*8.54)));
  }
  float grain=field(FlutterFragCoord().xy);
  c+=vec3((grain-.5)*.016);
  fragColor=vec4(clamp(c,0.,1.),1.);
}
