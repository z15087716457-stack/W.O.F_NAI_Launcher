#version 460 core
#include <flutter/runtime_effect.glsl>

// Tidal Atrium. A metre-scale camera looks across a single still water level.
// The distant envelope is 13.8 km away with a 3.65 km high concrete roof.
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
out vec4 fragColor;

const vec3 mist = vec3(.631,.787,.814);

const vec3 pearl = vec3(0.93,0.965,0.99);

const float wallZ = 13800.0;
const float ceilingY = 3650.0;
float sat(float a){return clamp(a,0.0,1.0);}
float sq(float a){return a*a;}
float fall(float a,float b,float x){return 1.0-smoothstep(a,b,x);}
float hash2(vec2 p){
  vec3 q = fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
  q += dot(q,q.yzx+33.33);
  return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
  vec2 a=floor(p),b=fract(p);
  b=b*b*(3.0-2.0*b);
  return mix(mix(hash2(a),hash2(a+vec2(1.,0.)),b.x),
             mix(hash2(a+vec2(0.,1.)),hash2(a+vec2(1.)),b.x),b.y);
}
float cloudNoise(vec2 p){
  mat2 m=mat2(1.61,1.19,-1.19,1.61);
  float f=.52*noise2(p);
  p=m*p+2.3;f+=.26*noise2(p);
  p=m*p;f+=.14*noise2(p);
  p=m*p;f+=.08*noise2(p);
  return f;
}
float seam(float x,float width,float aa){
  return fall(width-aa,width+aa,abs(fract(x+.5)-.5));
}
vec3 glaze(vec2 q,float a,vec3 paint){
  vec2 b=abs(fract(q+.5)-.5);
  float k=min(b.x,b.y);
  float fade=fall(.16,.56,a);
  float mortar=fall(.016-a,.016+a,k)*min(1.,.033/max(.012,a));
  float rim=fall(.039-a,.039+a,k)*min(1.,.058/max(.016,a));
  float side=fract((b.x<b.y?q.x:q.y)+.5)<.5?-.11:.13;
  return paint*(1.+fade*(.085*(hash2(floor(q))-.5)-.39*mortar+side*(rim-mortar)));
}

// Kilometres of recessed luminous panels. The parallax is in the water,
// while the ceiling and the far tiled walls approach a single fog colour.
vec3 vault(vec2 s){
  float z=ceilingY/max(.006,s.y);
  vec2 grid=vec2(s.x,1.)*z/1220.;
  vec2 cell=abs(fract(grid+.5)-.5);
  float state=hash2(floor(grid+.5)+2.);
  float m=max(cell.x,cell.y);
  float tile=max(seam(grid.x*6.,.021,.04),seam(grid.y*6.,.018,.062));
  vec3 c=vec3(.377,.451,.501)*(.9+.1*state);
  c*=1.-.14*tile-.38*exp(-42.*abs(m-.464));
  c+=.07*step(.47,m);
  float mask=smoothstep(.13,.24,state);
  float frame=max(cell.x-.18,cell.y-.336);
  c*=1.-.42*fall(.005,.023,abs(frame))*mask;
  float light=fall(-.018,-.005,frame);
  float rail=max(seam(grid.x*3.,.018,.016),seam(grid.y*6.,.015,.026));
  c+=vec3(.842,.823,.769)*mask*light*(1.-.33*rail);
  c+=vec3(.443,.436,.416)*mask*exp(-max(.0,frame)*8.);
  return c;
}
vec3 enclosure(vec2 s){
  float side=10800./max(.001,abs(s.x));
  float limit=min(wallZ,side);
  float roof=ceilingY/max(.001,s.y);
  float dist=min(roof,limit);
  vec3 c;
  if(roof<limit){
    c=vault(s);
    c*=1.-.37*exp(-abs(roof-limit)*.0025);
  }else{
    vec2 p=vec2(side<wallZ?limit:limit*s.x,limit*s.y);
    vec2 q=p/1420.;
    vec2 a=abs(fract(q+.5)-.5);
    float trim=abs(q.y-1.82);
    float grout=max(seam(q.x*14.,.023,.088),seam(q.y*14.,.023,.094));
    c=vec3(.491,.551,.586)*(.975+.081*hash2(floor(q*14.))-.092*grout);
    c*=1.-.42*exp(-(ceilingY-p.y)*.0025);
    c*=1.-.27*exp(-abs(wallZ-side)*.00038);
    c*=1.-.17*exp(-abs(a.x-.45)*31.);
    c+=vec3(.229,.247,.294)*exp(-abs(a.x-.14)*6.);
    c+=vec3(.176,.297,.308)*exp(-abs(s.y)*9.);
    c*=1.-.22*fall(.008,.015,trim);
    c+=pearl*fall(.0,.008,abs(trim-.028));
  }
  return mix(c,mist,1.-exp(-sq(dist/18600.)));
}
vec3 pier(vec3 src,vec2 s,float axis,float radius,float depth){
  float h=s.y*depth;
  float top=s.y-ceilingY/depth;
  float u=(s.x-axis)/radius;
  float k=abs(u);
  if(top>-.036){
    float d=abs(s.x-axis*s.y*depth/ceilingY);
    float w=radius*max(1.,s.y*depth/ceilingY);
    src*=1.-.39*exp(-max(d-w,0.)*23.)*smoothstep(-.036,.0,top);
  }
  if(k>1.04||h>ceilingY)return src;
  float facing=smoothstep(.52,.57,axis>0.?u:-u);
  vec3 c=mix(vec3(.645,.728,.768),vec3(.261,.403,.467),facing);
  c+=.08*sin(u*2.73);
  c*=1.-.1*seam(h*.009,.04,.061);
  c*=1.-.06*seam(u*5.,.04,.063);
  c*=1.-.31*exp(-abs(top)*39.);
  c+=vec3(.058,.206,.214)*exp(-h*.0012);
  return mix(src,mix(c,mist,1.-exp(-sq(depth/11910.))),fall(.977,1.022,k));
}
vec3 hall(vec2 s){
  float skew=1.+.36*(s.x-.23);
  vec2 wall=vec2((s.x-.23)/skew+.23,s.y/skew);
  vec3 c=enclosure(wall);
  c=pier(c,wall,-.503,.032,12080.);
  c=pier(c,wall,.011,.017,11100.);
  c=pier(c,wall,.416,.029,12620.);
  c=pier(c,wall,.55,.028,8600.);
  c=pier(c,wall,-.111,.024,8190.);
  c=pier(c,wall,-1.244,.059,4980.);
  float vapor=cloudNoise(s*vec2(6.,24.)+vec2(-uTime*.009,1.));
  float fog=fall(.016,.223,s.y-.053*(vapor-.5));
  c=mix(c,mist,.95*fog);
  c+=vec3(.072,.087,.096)*exp(-sq(s.y*19.))*(.22+vapor);
  return c;
}
float laces(vec2 p){
  float t=(uTime+4.5)*.56;
  vec2 z=p*1.44+vec2(-.17,.24)*t;
  z+=.44*sin(z.yx*1.56+t)+.24*sin(z.xy*2.26-t*1.44);
  float w=noise2(z);
  float m=noise2(1.46*z.yx+vec2(w*.86,.22*t));
  float a=abs(w-m);
  float b=abs(noise2(z*1.8+.14*t)-.5);
  return exp(-a*29.)+.53*exp(-b*38.);
}

// A square tiled column intersected independently by both the primary
// eye ray and its reflected ray. No repeated ray marching along the pool.
vec3 columnColor(vec3 color,vec3 origin,vec3 ray,vec3 spec,float rough){
  vec2 v=ray.xz;
  if(abs(v.x)<.0001 || v.y<.001)return color;
  vec2 a=(spec.xy-origin.xz)/v;
  vec2 width=spec.z/abs(v);
  vec2 nearHit=a-width;
  float depth=max(nearHit.x,nearHit.y);
  float farHit=min(a.x+width.x,a.y+width.y);
  if(farHit<depth || depth<.0)return color;
  vec3 p=origin+ray*depth;
  if(p.y<0. || p.y>ceilingY)return color;
  bool side=nearHit.x>nearHit.y;
  float coord=side?p.z-spec.y:p.x-spec.x;
  float u=clamp(coord/spec.z,-1.,1.);
  float lit=side?(spec.x<0.?.89:.34):(.54+.21*u);
  float tile=spec.z<5.?.32:.84;
  float levels=p.y/tile;
  float sheen=exp(-sq((u-.758)*8.))*smoothstep(.0,6.,p.y);
  float fade=exp(-p.y*1.04);
  vec3 porcelain=mix(vec3(.308,.414,.507),vec3(.919,.944,.925),lit);
  porcelain+=pearl*.072*sheen;
  porcelain*=1.-.16*exp(-abs(u+.67)*4.);
  porcelain+=.078*exp(-abs(abs(u)-.997)*68.);
  porcelain+=vec3(-.172,.159,.155)*fade;
  porcelain*=.78+.22*fall(.74,9.,p.y);
  porcelain*=1.-.146*exp(-sq((p.y-1.21)*.64));
  float band=fall(.446,.5,abs(levels-1.53));
  porcelain=mix(porcelain,vec3(.052,.298,.461)*(.78+.45*lit),.82*band);
  porcelain*=1.-.14*fall(.029,.174,abs(levels-2.34));
  if(rough<.5){
    porcelain=glaze(vec2(coord,p.y)/tile,depth*.00097/tile,porcelain);
    if(p.y<5.){
      porcelain+=vec3(.223,.42,.48)*laces(vec2(.69*coord,p.y))*exp(-.88*p.y);
    }
  }
  porcelain*=1.-.32*exp(-p.y*16.);
  float cover=smoothstep(.0,.0038*depth,farHit-depth+.001);
  float fog=1.-exp(-.0042*depth-p.y*.0031);
  return mix(color,mix(porcelain,mist,fog),cover);
}
vec3 supports(vec3 c,vec3 eye,vec3 dir,float reflected){
  c=columnColor(c,eye,dir,vec3(-75.,428.,7.8),reflected);
  c=columnColor(c,eye,dir,vec3(-64.4,165.,4.66),reflected);
  c=columnColor(c,eye,dir,vec3(11.,153.,3.78),reflected);
  c=columnColor(c,eye,dir,vec3(49.8,65.,4.03),reflected);
  c=columnColor(c,eye,dir,vec3(-19.74,25.1,2.75),reflected);
  return c;
}
vec2 slopeAt(vec2 p){
  float tm=uTime+4.5;
  vec2 v=p*vec2(.97,1.46);
  float coarse=noise2(p*.52+.13*tm);
  vec2 d=vec2(noise2(v+vec2(tm*.237,coarse)),noise2(v*1.28+vec2(coarse,-tm*.46)))-.5;
  d+=.44*(vec2(noise2(v*2.66+tm*.39),noise2(v*3.2-tm*.33))-.5);
  d+=.19*sin(vec2(3.9*p.x+4.8*p.y,6.21*p.y)+tm*.96+coarse*8.);
  return d;
}

vec3 water(vec3 p,vec3 ray,float d,vec3 orb){
  float t=uTime;
  vec2 tilt=slopeAt(p.xz)*.086;
  tilt*=mix(1.,.27,smoothstep(18.,148.,d));
  vec3 n=normalize(vec3(tilt.x,1.,tilt.y));
  vec3 view=normalize(ray);
  vec3 under=refract(view,n,.751);
  vec2 ground=p.xz+under.xz*(1.09/max(.2,-under.y));
  // Rounded tiled shelf cut away into a submerged vertical drop.
  vec2 delta=ground-vec2(16.6,76.9);
  vec2 q0=abs(delta*vec2(1.,.411))-vec2(12.6,24.52);
  float shelf=length(max(q0,0.))+min(0.,max(q0.x,q0.y))-4.61;
  shelf+=.13*sin(.24*ground.y+.67*ground.x);
  float deep=fall(-.54,.04,shelf)*fall(58.,115.,d);

  float illum=.36+.64*smoothstep(-2.,2.,ground.x+ground.y*.42-3.6);
  float caustic=laces(ground)*1.44*fall(24.,68.,d);
  vec3 shallow=mix(vec3(.033,.474,.524),vec3(.037,.671,.726),illum);
  shallow+=vec3(.31,.3,.252)*caustic*(.36+.96*illum);
  shallow*=.84+.28*noise2(ground*.58);
  shallow=glaze(ground*3.12,.0025*d,shallow);
  float depthMark=fall(.045,.124,abs(shelf-.274));
  shallow=mix(shallow,vec3(.021,.245,.353),depthMark*.89);
  shallow+=.44*vec3(.37,.898,.92)*fall(.0,.096,abs(shelf-.096));

  vec3 abyss=mix(vec3(.002,.034,.19),vec3(.018,.411,.601),exp(min(shelf,0.)*.88));
  abyss+=vec3(.008,.035,.072)*noise2(vec2(ground.x*.61,ground.y*.32)-t*.06);
  abyss+=exp(-abs(shelf)*3.)*.12*vec3(.0,.852,1.);
  vec3 col=mix(shallow,abyss,deep);
  vec3 r=reflect(view,n);
  vec2 s=r.xy/max(.12,r.z);
  float bright=pow(1.-sat(dot(-view,n)),3.);
  vec2 q=vec2(s.x,1.)*(ceilingY/1220.)/max(.07,s.y);
  vec2 cell=abs(fract(q+.5)-.5);
  float strip=fall(.12,.2,cell.x)*fall(.298,.361,cell.y);
  float light=smoothstep(.13,.24,hash2(floor(q+.5)+2.));
  vec3 refl=mix(vec3(.719,.873,.917),vec3(.148,.281,.31),smoothstep(.077,.41,s.y));
  refl+=pearl*strip*light*.558*smoothstep(.211,.423,s.y);
  refl=supports(refl,p,r,1.);
  float fresnel=.039+.79*bright;
  col=mix(col,refl,fresnel);
  col*=1.-.205*exp(-sq((p.x+18.4)*.24)-sq((p.z-24.)*.29));
  col+=vec3(.009,.045,.061)*smoothstep(.023,.059,tilt.x);
  col+=vec3(.61,.87,.99)*(.059*caustic+1.17*abs(tilt.y))*(1.-.58*deep);
  vec3 b=orb-p;
  float mirror=length(b-r*max(dot(b,r),0.));
  col=mix(col,vec3(.88,.083,.043),.69*fall(.21,.73,mirror));
  return col;
}
// Ceramic coping and the stainless-steel access ladder are modelled at
// human scale. The rail cross section is projected from its upright plane.
vec3 rail(vec3 c,vec3 ro,vec3 ray,vec2 mount){
  vec2 run=vec2(.4886,.87251);
  vec2 along=vec2(.87251,-.4886);
  float t=dot(mount-ro.xz,along)/min(-.01,dot(ray.xz,along));
  vec3 p=ro+ray*t;
  vec2 q=vec2(dot(p.xz-mount,run),p.y-.794);
  float side=q.x<0.?-1.:1.;
  vec2 axis=vec2(q.x,max(.0,q.y));
  vec2 radial=axis/max(.01,length(axis));
  float dist=length(axis)-.606;
  vec3 n=vec3(run.x*radial.x,radial.y,run.y*radial.x);
  vec3 rd=normalize(ray);
  vec3 crossway=vec3(along.x,0.,along.y);
  vec3 tangent=normalize(cross(crossway,n));
  vec3 planeRay=normalize(rd-tangent*dot(rd,tangent));
  vec3 sideN=normalize(cross(tangent,rd));
  float signedD=dist*dot(n,sideN);
  float cap=side<0.?.192:.012;
  if(t<0. || p.y<cap || abs(signedD)>.058)return c;
  float a=clamp(signedD/.048,-1.,1.);
  vec3 normal=a*sideN-sqrt(max(.0,1.-a*a))*planeRay;
  vec3 r=reflect(rd,normal);
  float stripe=abs(fract((r.x+r.z*.27)*4.7+.5)-.5);
  vec3 steel=mix(vec3(.047,.087,.121),vec3(.811,.906,.963),smoothstep(.14,.91,r.y));
  steel+=vec3(.082,.312,.371)*fall(-.19,.11,r.y);
  steel+=pearl*(.98*fall(.016,.102,stripe)+.39*exp(-sq((a-.71)*14.)));
  steel*=.65+.42*smoothstep(.193,.44,p.y);
  steel+=pearl*.44*pow(abs(a),5.);
  return mix(c,steel,fall(.031,.051,abs(signedD)));
}
vec3 landing(vec3 c,vec3 eye,vec3 ray){
  vec2 run=vec2(.4886,.87251);
  vec2 along=vec2(.87251,-.4886);
  vec2 origin=vec2(-4.05,7.54);
  vec3 p=eye+ray*((.20-eye.y)/ray.y);
  vec2 q=vec2(dot(p.xz-origin,along),dot(p.xz-origin,run));
  if(q.y<.0){
    float groove=fract(q.x*26.);
    float strip=fall(.062,.083,abs(q.y+.305));
    vec3 tile=glaze(q*2.84,.025,vec3(.557,.676,.755));
    tile*=1.-.22*exp(-sq((abs(q.x)-.52)*10.)-sq((q.y+.88)*3.));
    tile*=1.-.37*exp(-sq((q.y+.12)*16.));
    tile=mix(tile,vec3(.075,.244,.349),fall(.031,.041,abs(q.y+.452)));
    tile=mix(tile,vec3(.381,.495,.563)*(.37+.73*smoothstep(.16,.47,groove)),strip);
    tile+=vec3(.267,.283,.265)*fall(.011,.034,abs(q.y+.021));
    float anchor=length(vec2(abs(q.x)-.509,q.y+.606));
    tile*=1.-.82*exp(-12.*anchor);
    tile=mix(tile,vec3(.167,.229,.295)+.47*smoothstep(.074,.103,anchor),fall(.123,.144,anchor));
    c=tile;
  }else{
    c*=1.-.39*exp(-q.y*8.);
    float y=dot((eye-ray*eye.y/ray.y).xz-origin,run);
    c+=vec3(.13,.38,.404)*exp(-sq(y*12.));
    if(abs(q.x)<.61){
      float rung=abs(fract((q.y-.096)*4.6)-.5);
      c+=vec3(.093,.207,.231)*fall(.05,.185,rung)*fall(.47,.53,abs(q.x))*fall(1.36,1.71,q.y)*smoothstep(.762,.825,q.y);
    }
  }
  if(ray.x<-.229 && ray.x>-.86){
    c=rail(c,eye,ray,origin+.509*along);
    c=rail(c,eye,ray,origin-.509*along);
  }
  return c;
}
vec3 balloon(vec3 eye,vec3 ray,vec3 center,vec3 canvas){
  vec3 scale=vec3(1.,.807,1.);
  vec3 rd=ray*scale;
  vec3 v=(eye-center)*scale;
  float t=-dot(v,rd)/dot(rd,rd);
  vec3 foot=v+rd*t;
  float d=length(foot);
  if(d>.398){
    vec3 p=eye+ray*(center.z-eye.z)-center;
    float h=-p.y-.48;
    float w=p.x+.14*h+.061*sin(1.66*h+uTime*.66)*sin(h*1.8);
    float string=fall(.002,.023,abs(w))*smoothstep(-.02,0.,h)*fall(2.18,2.46,h);
    if(h<.065 && h>0.)string=max(string,fall(.012,.05,abs(w)));
    return mix(canvas,vec3(.312,.134,.104),string*.94);
  }
  vec3 n=normalize((foot-sqrt(max(0.,.158404-d*d)/dot(rd,rd))*rd)*scale);
  vec3 r=reflect(normalize(ray),n);
  float rim=pow(1.-sat(dot(-normalize(ray),n)),1.87);
  float bright=dot(n,vec3(.752,.547,-.32));
  vec3 latex=mix(vec3(.385,.002,.053),vec3(.988,.051,.009),smoothstep(-.86,.5,bright));
  latex+=vec3(.57,.218,.094)*pow(max(bright,0.),3.);
  latex+=vec3(.631,.242,.1)*rim;
  latex+=vec3(.267,.035,.049)*max(0.,-n.y);
  latex+=vec3(.037,.208,.243)*smoothstep(.43,1.,-r.y);
  float k=pow(max(.0,dot(n,normalize(vec3(.41,.49,-1.)))),113.);
  latex+=vec3(1.04,.95,.78)*k;
  vec2 bay=vec2(fract(r.x*4.)-.5,max(.0,r.y-.29)*4.);
  latex+=vec3(.61,.413,.37)*fall(.24,.368,length(bay))*smoothstep(.05,.17,r.y)*fall(-.49,-.11,r.x);
  return mix(canvas,latex,fall(.374,.398,d));
}

void main(){
  vec2 uv=FlutterFragCoord().xy/uRes;
  float aspect=uRes.x/uRes.y;
  float field=clamp(aspect,1.05,2.28);
  float t=uTime;
  float height=3.7+sin(t*.32)*.034-.09*uMouse.y;
  vec3 eye=vec3(.12*uMouse.x+.08*sin(t*.19),height,.08*cos(t*.21));
  vec3 ray=vec3((uv.x-.5)*field+.006*uMouse.x,.448-uv.y+.004*uMouse.y,1.);
  // Keep the balloon inside the clear part of a narrow desktop canvas.
  float anchor=mix(-2.49,-3.57,smoothstep(1.51,1.648,field));
  vec3 orb=vec3(anchor+.18*sin(t*.42),2.78+.137*cos(t*.71),13.29+.148*sin(t*.32));
  vec3 color;
  float d=height/max(-ray.y,.0001);
  if(d>1600.){
    color=hall(ray.xy);
  }else{
    vec3 p=eye+ray*d;
    color=water(p,ray,d,orb);
    float fog=1.-exp(-d*.0017-sq(d*.0014));
    color=mix(color,mist+pearl*.067,fog);
  }
  color=supports(color,eye,ray,.0);
  if(ray.y<-.226 && ray.x<.074) color=landing(color,eye,ray);
  color=balloon(eye,ray,orb,color);
  color=pow(max(vec3(.0),color),vec3(1.25,1.16,1.069));
  color*=1.06-.48*sq(uv.x-.5)-.47*sq(uv.y-.46);
  color+=.027*(hash2(floor(uv*uRes))-.5);
  fragColor=vec4(clamp(color,0.,1.),1.);
}
