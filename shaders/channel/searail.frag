#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRes;
uniform float uTime;
uniform float uFlow;
uniform vec2 uMouse;
uniform float uScroll;
uniform vec4 uW0;
uniform vec4 uW1;
uniform vec4 uW2;
uniform float uEnergy;
out vec4 fragColor;

float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453123); }
float noise(vec2 p){
  vec2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
  return mix(mix(hash(i),hash(i+vec2(1,0)),f.x), mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x), f.y);
}
float fbm(vec2 p){
  float v=0.0, a=0.5; mat2 m=mat2(0.8,0.6,-0.6,0.8);
  for(int i=0;i<5;i++){ v+=a*noise(p); p=m*p*2.02+vec2(5.7,-3.1); a*=0.5; }
  return v;
}

// 梦幻千与千寻式黄昏天空 + 精致双色复古海原电车（无车顶怪异凸起，带细腻窗格、水花尾迹与柔和倒影！）
vec3 mirrorSky(vec3 rd, float t, float trainX, float energy, bool isRefl){
  float y = max(0.0, rd.y);
  vec3 hor = vec3(0.90, 0.56, 0.54);
  vec3 mid = vec3(0.45, 0.41, 0.68);
  vec3 top = vec3(0.11, 0.21, 0.46);
  vec3 sky = mix(hor, mid, smoothstep(0.0, 0.24, y));
  sky = mix(sky, top, smoothstep(0.18, 0.66, y));

  vec3 sunDir = normalize(vec3(-0.34, 0.14, 1.0));
  float sd = max(dot(rd, sunDir), 0.0);
  sky += vec3(0.95, 0.76, 0.58) * pow(sd, 10.0) * 0.34;
  sky += vec3(1.00, 0.92, 0.78) * smoothstep(0.9972, 0.9994, sd) * 0.72;

  if(rd.y > -0.02){
    vec2 cUv = vec2(rd.x * 1.45 + 0.12, rd.y * 2.35 - 0.08);
    float tower1 = exp(-pow((rd.x - 0.40) * 2.5, 2.0)) * smoothstep(0.48, 0.04, rd.y);
    float tower2 = exp(-pow((rd.x + 0.46) * 2.2, 2.0)) * smoothstep(0.40, 0.03, rd.y);
    float n1 = fbm(cUv * 2.6 + vec2(t * 0.014, 0.0));
    float n2 = fbm(cUv * 5.2 - vec2(t * 0.020, 0.0));
    float cloudShape = smoothstep(0.38, 0.66, n1 * 0.70 + n2 * 0.30 + (tower1 + tower2) * 0.44) * smoothstep(0.0, 0.07, rd.y);
    float sunRim = smoothstep(0.40, 0.78, n1 + sd * 0.28 - rd.y * 0.32);
    vec3 clShadow = vec3(0.30, 0.28, 0.50);
    vec3 clLit    = vec3(0.94, 0.74, 0.68);
    sky = mix(sky, mix(clShadow, clLit, sunRim), cloudShape * 0.86);
  }

  // ── 复古流线型三节海原电车（连续平滑驶过天际，绝无车顶怪异凸起！）──
  // 每节长 0.155，共 3 节宽 0.47，比例优雅修长，车顶平滑微圆
  float tx = rd.x - trainX;
  float ty = rd.y - 0.002;
  float halfLen = 0.245;

  if(abs(tx) < halfLen + 0.28 && ty > -0.006 && ty < 0.085){
    // 1) 车尾拖曳在水面上的纤细发光白色水花尾迹（向右行驶，尾迹在左侧！）
    float behind = clamp((-tx - halfLen) / 0.24, 0.0, 1.0);
    float wakeRibbon = step(tx, halfLen) * step(-halfLen - 0.24, tx)
                     * smoothstep(0.011, 0.0, abs(ty - 0.002))
                     * (tx < -halfLen ? (1.0 - behind) * 0.78 : 0.88);
    float wakeFoam = 0.72 + 0.28 * sin(tx * 120.0 - t * 9.0);
    sky = mix(sky, vec3(1.00, 0.93, 0.88), wakeRibbon * wakeFoam * (isRefl ? 0.45 : 0.72));

    // 2) 三节车厢与精致圆角车顶
    float carLen = 0.162;
    float localX = mod(tx + halfLen, carLen) - carLen * 0.5;
    float inTrain = step(abs(tx), halfLen);
    float couplerGap = smoothstep(0.076, 0.073, abs(localX));
    // 车顶微微弧形收口 + 车头前额流线微倾
    float endTaper = smoothstep(halfLen, halfLen - 0.022, abs(tx));
    float roofH = 0.040 + 0.005 * endTaper * smoothstep(0.078, 0.045, abs(localX));
    float inHeight = smoothstep(-0.001, 0.003, ty) * smoothstep(roofH + 0.003, roofH - 0.002, ty);
    float carBody = inTrain * couplerGap * inHeight;
    // 车厢连接处黑色柔性风挡（比车身略低一点，真实铁路细节！）
    float gangway = inTrain * (1.0 - couplerGap) * smoothstep(0.004, 0.007, ty) * smoothstep(0.036, 0.033, ty);

    if(carBody > 0.01 || gangway > 0.01){
      // 千与千寻海原电铁经典双色涂装：深红酒红下裙 + 复古奶油米上窗带 + 深灰车顶与底架
      vec3 roofCol  = vec3(0.20, 0.16, 0.26);
      vec3 creamCol = vec3(0.68, 0.54, 0.56);
      vec3 crimCol  = vec3(0.46, 0.14, 0.19);
      vec3 bogieCol = vec3(0.11, 0.09, 0.16);

      vec3 bodyC = bogieCol;
      bodyC = mix(bodyC, crimCol,  smoothstep(0.006, 0.009, ty));
      bodyC = mix(bodyC, creamCol, smoothstep(0.020, 0.023, ty));
      bodyC = mix(bodyC, roofCol,  smoothstep(0.037, 0.040, ty));
      // 柔和的金色腰线饰条
      float stripe = smoothstep(0.0022, 0.0005, abs(ty - 0.021));
      bodyC = mix(bodyC, vec3(0.95, 0.78, 0.58), stripe * 0.65);

      // 每节车厢 5 扇规整精巧的暖琥珀车窗（在 160p 下清晰不糊，且倒影中柔和成竖向水光！）
      float winU = (localX + 0.068) / 0.136; // 0..1 沿单节车厢
      float winPhase = fract(winU * 5.0);
      float inWinRow = step(0.02, winU) * step(winU, 0.98) * step(0.18, winPhase) * step(winPhase, 0.82);
      float inWinY = smoothstep(0.021, 0.023, ty) * smoothstep(0.036, 0.034, ty);
      float winMask = inWinRow * inWinY;

      // 窗内温暖灯火（偶尔几扇隐约有极淡的深色旅人剪影，宫崎骏神韵！）
      float winIdx = floor((tx + halfLen) * 32.0);
      float passenger = smoothstep(0.42, 0.24, abs(winPhase - 0.5)) * smoothstep(0.030, 0.024, ty) * step(0.72, hash(vec2(winIdx, 3.1)));
      vec3 warmWin = mix(vec3(1.00, 0.86, 0.52), vec3(1.00, 0.94, 0.72), smoothstep(0.022, 0.034, ty)) * (1.18 + energy * 0.22);
      warmWin *= (1.0 - passenger * 0.42);

      // 在水中倒影里稍微柔化车窗，呈现梦幻水光晕染而不是生硬马赛克块！
      if(isRefl){
        vec3 reflCol = mix(bodyC * 0.82, warmWin * 0.86, smoothstep(0.014, 0.036, ty) * 0.62);
        sky = mix(sky, reflCol, clamp(carBody + gangway, 0.0, 1.0) * 0.78);
      } else {
        vec3 finalCar = mix(bodyC, warmWin, winMask);
        finalCar = mix(vec3(0.12, 0.10, 0.18), finalCar, carBody);
        // 远景黄昏大气柔和轻雾包裹，避免生硬贴纸感
        finalCar = mix(finalCar, vec3(0.78, 0.54, 0.58), 0.14);
        sky = mix(sky, finalCar, clamp(carBody + gangway, 0.0, 1.0));
      }
    }

    // 3) 车头正前方一盏温暖小巧的复古前照灯与柔和光锥
    float headLamp = exp(-length(vec2(tx - halfLen, ty - 0.019) * vec2(38.0, 62.0)));
    float headCone = smoothstep(-0.01, 0.14, tx - halfLen) * exp(-(tx - halfLen) * 9.0) * exp(-abs(ty - 0.017) * 55.0);
    sky += vec3(1.00, 0.90, 0.62) * (headLamp * 0.90 + headCone * 0.34) * (1.0 + energy * 0.35);
  }
  return sky;
}

// 单槽位柔和圆环水波（支持 3 个重叠波纹同时自然扩散，连点零抽搐！）
void addRipple(vec2 wpXZ, vec2 roXZ, vec4 wave, inout vec2 grad, inout float shimmer){
  if(wave.w < 0.001) return;
  vec2 center = vec2(roXZ.x + wave.x * 2.8, roXZ.y + 6.2 - wave.y * 2.4);
  vec2 delta = wpXZ - center;
  float d = length(delta);
  float r = 0.25 + wave.z * 13.5;
  float env = exp(-abs(d - r) * 1.15) * wave.w;
  float w = sin((d - r) * 6.2) * env * 0.075;
  grad += normalize(delta + vec2(1e-4)) * w;
  shimmer += abs(w);
}

void main(){
  vec2 p = (vec2(FlutterFragCoord().x, uRes.y - FlutterFragCoord().y) - 0.5*uRes) / min(uRes.x, uRes.y);
  float t = uTime;

  vec3 ro = vec3(uMouse.x * 0.42, 0.88 - uMouse.y * 0.18, uFlow * 0.65 - uScroll * 1.8);
  vec3 rd = normalize(vec3(p.x, p.y - 0.04, 1.28));
  float yaw = uMouse.x * 0.16;
  float pitch = -uMouse.y * 0.11;
  rd.yz = mat2(cos(pitch),-sin(pitch),sin(pitch),cos(pitch)) * rd.yz;
  rd.xz = mat2(cos(yaw),-sin(yaw),sin(yaw),cos(yaw)) * rd.xz;

  // 列车永不瞬移！沿无限地平线连续滑行（点击只通过 uFlow 顺滑轻加速！）
  float trainX = mod(uFlow * 0.055 + 0.88, 2.2) - 1.10;
  vec3 col = mirrorSky(rd, t, trainX, uEnergy, false);

  // ── 浅水天空之镜 + 半淹木枕与双股钢轨 ──
  float waterY = 0.0;
  if(rd.y < -0.001){
    float tw = (waterY - ro.y) / rd.y;
    vec3 wp = ro + rd * tw;

    vec2 ripGrad = vec2(0.0);
    float ripShim = 0.0;
    addRipple(wp.xz, ro.xz, uW0, ripGrad, ripShim);
    addRipple(wp.xz, ro.xz, uW1, ripGrad, ripShim);
    addRipple(wp.xz, ro.xz, uW2, ripGrad, ripShim);

    float microW = (sin(wp.x * 3.2 + t * 0.8) * cos(wp.z * 2.5 - t * 0.6)) * 0.0055;
    vec3 wn = normalize(vec3(microW + ripGrad.x, 1.0, microW * 1.2 + ripGrad.y));

    vec3 refRd = reflect(rd, wn);
    vec3 refSky = mirrorSky(refRd, t, trainX, uEnergy, true);

    // 列车车窗在水面拖出的温柔垂直暖金光柱倒影
    float trRefX = exp(-pow((rd.x - trainX) * 4.5, 2.0)) * smoothstep(-0.22, -0.002, rd.y);
    refSky += vec3(1.00, 0.80, 0.48) * trRefX * (0.14 + 0.06 * sin(wp.z * 5.0 - t * 2.0));

    float railDist = min(abs(wp.x - 0.56), abs(wp.x + 0.56));
    float isRail = smoothstep(0.060, 0.022, railDist);
    float sleeperZ = abs(fract(wp.z * 1.25) - 0.5);
    float isSleeper = smoothstep(0.22, 0.13, sleeperZ) * smoothstep(0.95, 0.85, abs(wp.x));

    vec3 subTrack = mix(refSky * 0.93, vec3(0.20, 0.17, 0.30), isSleeper * 0.54 * exp(-tw * 0.045));
    vec3 railCol  = mix(vec3(0.32, 0.28, 0.44), vec3(0.98, 0.80, 0.68), 0.55);
    col = mix(subTrack, railCol, isRail * 0.84 * exp(-tw * 0.026));
    col += vec3(1.00, 0.93, 0.86) * min(ripShim, 0.22) * 3.2;

    float fog = 1.0 - exp(-tw * 0.019);
    col = mix(col, vec3(0.84, 0.58, 0.62), fog * 0.54);
  }

  // ── 右侧沿铁道退远的半淹木电线杆与悬链电线（外移至 x=2.45，为中央列车留出干净呼吸舞台！）──
  for(int i=0; i<7; i++){
    float pz = floor(ro.z / 7.2 + 1.0 + float(i)) * 7.2;
    float dz = pz - ro.z;
    if(dz > 1.5 && dz < 54.0 && rd.z > 0.15){
      vec3 pp = ro + rd * (dz / rd.z);
      float px = pp.x - (2.45 + pp.y * 0.032);
      float inPole = smoothstep(0.080, 0.040, abs(px)) * step(-0.05, pp.y) * step(pp.y, 3.65);
      float inArm  = smoothstep(0.54, 0.47, abs(px)) * smoothstep(0.065, 0.026, abs(pp.y - 3.25));
      float poleMask = max(inPole, inArm);
      float refPole = smoothstep(0.086, 0.042, abs(pp.x - (2.45 - pp.y * 0.032))) * step(-3.65, pp.y) * step(pp.y, 0.0);
      float fogP = exp(-dz * 0.035);
      vec3 silCol = mix(vec3(0.68, 0.48, 0.58), vec3(0.15, 0.13, 0.24), fogP);
      col = mix(col, silCol, poleMask * 0.88);
      col = mix(col, silCol, refPole * 0.30);
    }
  }
  if(rd.x > 0.02 && rd.z > 0.12){
    for(int w=0; w<2; w++){
      float wx = w == 0 ? 2.86 : 2.18;
      float tw = (wx - ro.x) / rd.x;
      if(tw > 1.8 && tw < 48.0){
        vec3 wp = ro + rd * tw;
        float span = fract(wp.z / 7.2) - 0.5;
        float wireY = 3.22 - (0.25 - span * span) * 1.15;
        float wire = smoothstep(0.040, 0.014, abs(wp.y - wireY));
        float fogW = exp(-tw * 0.045);
        col = mix(col, vec3(0.18, 0.15, 0.28), wire * fogW * 0.62);
      }
    }
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
