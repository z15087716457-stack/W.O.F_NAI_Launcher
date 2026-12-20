#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform vec4 uLens;
uniform float uInside;
uniform sampler2D uAtlas;
out vec4 fragColor;

// Two 2:1 projections with 20% extra scenery per side. Below them sit the
// cloud and steam fields, trolley parts and three periodic wave scales.
const vec2 atlas = vec2(2240.,2720.);
vec4 plate(vec2 p) {
  vec2 xy=clamp((p+vec2(.2,0.))*vec2(1600.,800.),vec2(.5),vec2(2239.5,799.5));
  vec4 layer=texture(uAtlas,(xy+vec2(0.,800.*uInside))/atlas);
  return vec4(layer.rgb/max(.2,layer.a),layer.a);
}
vec4 haze(vec2 p) {
  vec2 xy=clamp((p+vec2(.2,0.))*vec2(1120.,560.),vec2(.5),vec2(1567.5,559.5));
  return texture(uAtlas,(xy+vec2(0.,1600.+560.*uInside))/atlas);
}
vec4 wave(vec2 p,float level) {
  // One wrapping texel around each tile avoids a seam at the repeat.
  vec2 cell=level<.55?vec2(1601.,256.):(level<1.45?vec2(1861.,128.):vec2(1993.,64.));
  vec4 n=texture(uAtlas,(vec2(cell.x,2412.)+fract(p)*cell.y)/atlas);
  return vec4(n.rgb/max(.49,n.a),2.*n.a-1.);
}
float grain(vec2 p){
 vec3 k=fract(p.xyx*vec3(.1618,.1931,.1142));
 k+=dot(k,k.zxy+19.19);
 return fract((k.y+k.z)*k.x);
}
float g(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}

// The plate stores the waterline per column in its alpha channel.
// Intersect the flat surface in camera space before perturbing its reflection.
vec3 sea(vec2 v,vec4 base,float edge){
 float line=mix(.705,.678,uInside);
 float y=max(.00016,v.y-line);
 float h=max(0.,v.y-edge);
 float z=1./(.006+y);

 float k=.235-.033*uInside;
 float dist=1.-smoothstep(.001,.195,y);
 vec2 p=vec2((v.x-.5+.088*uInside)*k,.21-.076*uInside)*z;
 float rate=.011*uTime;
 float mip=clamp(-1.25+2.25*dist,0.,2.);
 vec4 n0=wave(p+vec2(-.93,-.67)*rate,mip)-.5;
 vec4 n1=wave(p*vec2(2.01,2.52)+rate*vec2(.57,-1.42)+n0.zz*.026,mip+.34)-.5;
 vec4 n2=wave(p*vec2(5.33,6.26)+rate*vec2(-1.39,2.17)-n1.zw*.016,mip+.71)-.5;
 vec4 n3=wave(p*vec2(11.17,14.57)+rate*vec2(.86,4.54),mip+1.02)-.5;
 vec2 n=(n0.xy+.68*n1.xy+.471*n2.xy+.316*n3.xy);
 float peaks=1.42*n0.z+.77*n1.z+.47*n2.z+.17*n3.w;
 float tide=n.y*.72+n.x*(v.x-.5)*.65;
 float scale=(1.-.788*uInside)*(.21+.79*smoothstep(.014,.22,y));
 vec2 q=vec2(v.x,2.*edge-v.y);
 q+=vec2(n.x*.139-n.y*(v.x-.49)*.32,tide*.86)*scale;
 q.y=min(edge-.003,edge-.009-abs(edge-q.y));

 vec3 sky=plate(q).rgb;
 float depth=clamp(y*.61-tide*.29*scale,0.,.85);
 float fres=pow(1.-depth,5.);
 float light=sat(.59+1.25*tide+.47*n2.w+.19*peaks);
 float clear=sat(.56+.81*peaks+.21*tide-.4*n1.w);
 float crest=smoothstep(.52,.91,peaks-.31*tide+.24*n2.w+.21*n3.w);
 float lane=.44+.56*g((v.x-.36)*3.85);
 vec3 deep=mix(vec3(.002,.061,.174),vec3(.016,.289,.419),clear);
 if(uInside>.5){
   float shadow=smoothstep(.35,.66,base.g);
   deep=mix(vec3(.016,.161,.186),vec3(.061,.691,.517),shadow*.84+.15*clear);
   deep*=.54+.44*clear;
   deep+=vec3(.106,.155,.148)*g((v.x-.435)*5.7)*(.35+clear);
 }
 float sheen=(.154+.55*fres)*(.23+.91*light);
 vec3 c=mix(deep,sky,sheen*(.635+.88*uInside));
 c+=vec3(.026,.089,.149)*(.55+.45*light)*dist;
 c+=vec3(.81,.96,.98)*crest*(.28-.21*uInside);
 float solar=mix(.106,.448,uInside),spread=mix(.074,.031,uInside);
 float glitter=smoothstep(.014,.089,y)*g((v.x-solar+n.x*.41)/spread)*g((tide+.197-y*.43)*10.);
 c+=vec3(1.4,1.25,1.04)*(glitter*1.19+g((v.x-solar)*6.4)*.15*light);
 float speck=pow(sat(.36-.64*n3.x+.57*n2.z-.72*n1.y),8.);
 c+=speck*vec3(1.,.953,.789)*(1.13-.61*uInside)*lane;
 float nearness=smoothstep(.0004,.075+.043*uInside,y);
 vec3 distant=mix(vec3(.217,.457,.649),vec3(.651,.853,.879),uInside);
 c=mix(mix(distant,sky,.29*smoothstep(.001,.023,y)),c,nearness);
 c+=vec3(.17,.22,.218)*(1.-smoothstep(.0,.012,y));
 if(uInside>.5){
   float foam=smoothstep(.57,.91,.5+n2.w+n1.w+.34*n0.w);
   c+=vec3(.51,.86,.81)*g(h*97.)*foam*.59;
 }
 return c;
}
void main(){
 vec2 uv=FlutterFragCoord().xy/uRes;
 vec2 v=uLens.xy+(uv-.5)*uLens.zw;
 vec4 base=plate(v);
 vec3 c=base.rgb;
 if(base.a<.70){
   float edge=min(v.y,.67+(base.a*255.-52.)/850.);
   c=sea(v,base,edge);
 }
 if(v.y<.805){
  vec2 air=v+vec2(cos(v.y*39.+v.x*9.+.19*uTime),sin(v.x*45.-uTime*.15)+sin(v.y*21.+.06*uTime))*(.00154+.0013*uInside);
  vec2 wind=mix(vec2(.072,.006),vec2(.089,-.056),uInside);
  float j=fract(uTime*(.016+.033*uInside)),l=fract(j+.5);
  vec4 gas=mix(haze(air-wind*(j-.5)),haze(air-wind*(l-.5)),.5+.5*cos(j*6.283185));
  float speed=haze(v-vec2(.048,.111)+.021*vec2(sin(uTime*.083),cos(uTime*.06))).a;
  c*=1.-speed*.086*(1.-uInside);
  c=mix(c,gas.rgb/max(.0001,gas.a),sat(gas.a));
 }
 if(uInside>.5){
   float metal=(1.-smoothstep(.23,.39,c.r))*smoothstep(.04,.22,c.g);
   float basezone=g((v.y-.678)*11.)*smoothstep(.18,.33,abs(v.x-.42))*metal;
   float x=wave(vec2(v.x,.65*v.y)+vec2(.004,.01)*uTime,1.26).a;
   float y=wave(vec2(-v.x,.76*v.y)+vec2(.006,.004)*uTime,1.1).a;
   c+=vec3(.098,.243,.156)*basezone*g((.96-x-y)*7.);
   float beam=.5+.5*sin((v.x-.26*v.y)*83.+cos(uTime*.066)*1.74);
   c+=vec3(.075,.062,.046)*beam*g((v.x-.1-.2*v.y)*7.6)*g((v.y-.12)*3.);
 }else{
   float cloudShadow=haze(vec2(v.x+.095-.012*sin(.14*uTime),v.y-.089)).a;
   c*=1.-cloudShadow*.083;
   c+=vec3(.027,.016,.002)*g((v.y-.676)*17.)*g((v.x-.36)*4.7);
 }
 vec2 r=v-mix(vec2(.084,.066),vec2(.397,.038),uInside);
 float scatter=g(length(r*vec2(4.,2.6)));
 c+=vec3(.053,.037,.016)*scatter*(.64+.185*sin(.24*uTime)+.126*cos(.415*uTime));
 c*=1.022-.096*(pow(1.83*abs(v.x-.5),4.)+pow(2.*abs(v.y-.5),4.));
 // Roll off bright panels before the common bloom pass.
 c-=.29*max(vec3(0.),c-.70);
 c+=.018*(grain(floor(FlutterFragCoord().xy))-.5);
 fragColor=vec4(clamp(c,0.,1.),1.);
}
