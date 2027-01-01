import 'package:flutter/widgets.dart';

/// 画布视觉通道：全窗口动态实时世界与字符艺术舞台。
///
/// 界面只吃这份契约：
/// - [ChannelBackdrop]（`channel_layer.dart`）画在图块**下面**：支持 22 景 GPU 实时世界与
///   5 景字符艺术主题，固定恒定开销、支持柔和鼠标视差与画布点击互动；
/// - [ChannelSettingsSection]（`channel_settings.dart`）是显示设置弹层里的一节（生图页已接好，见
///   `GenCanvasData.channel` / `GenActions.onChannelChanged`）。
///
/// 坐标：世界坐标与现有画布引擎一致（`canvas_feed_layout.dart`：组水平居中于 x = 0、组间距 340、
/// 新组插在最上面），屏幕 = 世界 × scale + offset（同 `CanvasCamera`）。

/// 画布视觉通道主题（22 景实时世界 + 5 景字符艺术）；顺序 = 设置里卡片的顺序。
enum ChannelTheme {
  // ── 实时世界 · 22 景（GPU Fragment Shader）──

  /// 01 · 后室黄廊 · 无人值守（零号层与无底中庭，断电时红椅换位）
  level0,

  /// 02 · 隐雾利维坦（冷海船灯、垂须与雾中的鳃光）
  leviathanWall,

  /// 03 · 海上铁道 · 晴空线（夏云、浅海和蓝白电车）
  searail,

  /// 04 · 浮灯古城 · 长夜未央（万家灯火与雨夜长廊）
  lanterndrift,

  /// 05 · 核冬荒原 · 第十七层（雪线之上与最后的供暖，共用风雪进度）
  nuclearWinter,

  /// 06 · 地下砼渊（PS1 像素无尽蓄水巨厅）
  subterraneanCistern,

  /// 07 · 砼巨坝 · 天河（坝顶铁路与七号坝段观测站）
  brutalistDam,

  /// 08 · 奥尼尔殖民地 · 子午线（白昼展望台与入夜穹顶）
  oneillColony,

  /// 09 · 无垠泳池（封闭巨厅、浅滩与深蓝水域）
  tidalAtrium,

  /// 10 · 悬城 · 垂天（血肉双城、输电塔与沿丝上行的雨）
  hangingCity,

  /// 11 · 零号街区（雨夜巨构、暖窗与湿石板上的倒影）
  districtZero,

  /// 12 · 白色工业海（外海白鳍与无人规格）
  whiteFoundry,

  /// 13 · 千瀑水都 · 潮汐钟（云上水门与花港长廊，共用惊鸥进度）
  tideBells,

  /// 14 · 沉眠之城（禁航海域与无人街区，全城熄灯）
  sleepingHarbor,

  /// 15 · 星期八的午后（没有人在家与夏天没有尽头）
  eighthAfternoon,

  /// 16 · 退潮之后（消失的海与一等舱）
  afterTheEbb,

  /// 17 · 环海（海滩与天顶相连的环形世界）
  ringSea,

  /// 18 · 北海环城（越过混凝土平原的列车与海岸环城）
  northCoast,

  /// 19 · 深蓝工业区（淹没的街道与仍在运行的无人铁路）
  deepBlue,

  /// 20 · 玻璃纪元（客厅与卧室，平原上的玻璃巨构）
  glassAge,

  /// 21 · 海平面以下（海堤远眺与旧城天台）
  seaWall,

  /// 22 · 温床（脂海远眺与冠下仰望）
  warmBed,

  // ── 字符艺术 · 5 景（ASCII Glyph Atlas）──

  /// 23 · 深海浮游（生物荧光水母 + 3D 振翅蝠鲼 + 盲文微雾）
  pelagic,

  /// 24 · 暮光云海（体积积雨云 + 暮光紫金前向散射银边）
  nimbus,

  /// 25 · 晴空云海（湛蓝晴空 + 雕塑雪白积雨云）
  cumulus,

  /// 26 · 极光雪原（双幕丝带极光 + 雕塑雪山谷 + 侧翼松林 + 视差斜雪）
  aurora,

  /// 27 · 声纹潮汐（真隐藏面消除 3D 声纹山脊 + 等高线切面）
  strata;

  /// 是否属于 GPU 实时着色器世界（其余 5 个为字符艺术主题）。
  bool get isShaderWorld => index < pelagic.index;

  /// 是否拥有双视角。
  bool get hasAltView =>
      this == ChannelTheme.level0 ||
      this == ChannelTheme.lanterndrift ||
      this == ChannelTheme.nuclearWinter ||
      this == ChannelTheme.brutalistDam ||
      this == ChannelTheme.oneillColony ||
      this == ChannelTheme.whiteFoundry ||
      this == ChannelTheme.tideBells ||
      this == ChannelTheme.sleepingHarbor ||
      this == ChannelTheme.eighthAfternoon ||
      this == ChannelTheme.afterTheEbb ||
      this == ChannelTheme.glassAge ||
      this == ChannelTheme.seaWall ||
      this == ChannelTheme.warmBed;
}

/// 关闭（保留现有底纹，本层什么都不画）／固定一个主题／每次启动随机抽取一个。
enum ChannelMode { off, fixed, random }

/// 浓淡：整体亮度与氛围显现度。
enum ChannelLevel {
  soft(0.72),
  standard(1.0),
  strong(1.36);

  const ChannelLevel(this.factor);
  final double factor;
}

/// 用户设置。除 [seed] 外都要持久化（存在现有画布显示设置旁边）。
@immutable
class ChannelSettings {
  const ChannelSettings({
    this.mode = ChannelMode.random,
    this.fixed = ChannelTheme.tidalAtrium,
    this.pool = allThemes,
    this.level = ChannelLevel.strong,
    this.sideTransparency = defaultSideTransparency,
    this.ruler = true,
    this.motion = true,
    this.highDefinition = true,
    this.altView = false,
    this.seed = 0,
  });

  /// 默认侧栏透光度（0.0 = 完全不透明实底，1.0 = 最大玻璃通透）。
  static const double defaultSideTransparency = 0.45;

  /// 22 景实时着色器世界。
  static const Set<ChannelTheme> shaderWorlds = {
    ChannelTheme.level0,
    ChannelTheme.leviathanWall,
    ChannelTheme.searail,
    ChannelTheme.lanterndrift,
    ChannelTheme.nuclearWinter,
    ChannelTheme.subterraneanCistern,
    ChannelTheme.brutalistDam,
    ChannelTheme.oneillColony,
    ChannelTheme.tidalAtrium,
    ChannelTheme.hangingCity,
    ChannelTheme.districtZero,
    ChannelTheme.whiteFoundry,
    ChannelTheme.tideBells,
    ChannelTheme.sleepingHarbor,
    ChannelTheme.eighthAfternoon,
    ChannelTheme.afterTheEbb,
    ChannelTheme.ringSea,
    ChannelTheme.northCoast,
    ChannelTheme.deepBlue,
    ChannelTheme.glassAge,
    ChannelTheme.seaWall,
    ChannelTheme.warmBed,
  };

  /// 5 景字符艺术主题。
  static const Set<ChannelTheme> asciiThemes = {
    ChannelTheme.pelagic,
    ChannelTheme.nimbus,
    ChannelTheme.cumulus,
    ChannelTheme.aurora,
    ChannelTheme.strata,
  };

  /// 全部 27 景主题。
  static const Set<ChannelTheme> allThemes = {...shaderWorlds, ...asciiThemes};

  final ChannelMode mode;

  /// “固定一个”时用哪个主题。
  final ChannelTheme fixed;

  /// “每次随机”时参与启动抽取的主题，界面保证至少两个。
  final Set<ChannelTheme> pool;
  final ChannelLevel level;

  /// 左右侧边栏透出背景的程度（0.0 = 纯实底不透，1.0 = 通透玻璃）。
  final double sideTransparency;

  /// 时间刻度：每批左上角的“时间 · 张数”和换日分隔线。
  final bool ruler;

  /// 空闲微动。系统“减少动态效果”时界面自己停，不用接线方管。
  final bool motion;

  /// 高清场景使用高分辨率贴图和窗口实际像素。关闭后使用轻量资源。
  final bool highDefinition;

  /// 当前场景采用第二视角。
  final bool altView;

  /// 本次会话的随机种子：决定本次启动抽到的主题与字符元素布局。**不持久化**——每次启动换一个
  /// （且结合上次记录避开连续重复），在设置里点“换一个”时会带着新种子提交设置。
  final int seed;

  ChannelSettings copyWith({
    ChannelMode? mode,
    ChannelTheme? fixed,
    Set<ChannelTheme>? pool,
    ChannelLevel? level,
    double? sideTransparency,
    bool? ruler,
    bool? motion,
    bool? highDefinition,
    bool? altView,
    int? seed,
  }) => ChannelSettings(
    mode: mode ?? this.mode,
    fixed: fixed ?? this.fixed,
    pool: pool ?? this.pool,
    level: level ?? this.level,
    sideTransparency: (sideTransparency ?? this.sideTransparency)
        .clamp(0.0, 1.0)
        .toDouble(),
    ruler: ruler ?? this.ruler,
    motion: motion ?? this.motion,
    highDefinition: highDefinition ?? this.highDefinition,
    altView: altView ?? this.altView,
    seed: seed ?? this.seed,
  );

  @override
  bool operator ==(Object other) =>
      other is ChannelSettings &&
      other.mode == mode &&
      other.fixed == fixed &&
      other.pool.length == pool.length &&
      other.pool.containsAll(pool) &&
      other.level == level &&
      (other.sideTransparency - sideTransparency).abs() < 1e-6 &&
      other.ruler == ruler &&
      other.motion == motion &&
      other.highDefinition == highDefinition &&
      other.altView == altView &&
      other.seed == seed;

  @override
  int get hashCode => Object.hash(
    mode,
    fixed,
    Object.hashAllUnordered(pool),
    level,
    (sideTransparency * 1000).round(),
    ruler,
    motion,
    highDefinition,
    altView,
    seed,
  );

  @override
  String toString() =>
      'ChannelSettings(${mode.name}, fixed: ${fixed.name}, '
      'pool: ${[for (final t in ChannelTheme.values)
        if (pool.contains(t)) t.name]}, '
      '${level.name}, sideTransparency: ${(sideTransparency * 100).round()}%, '
      'ruler: $ruler, motion: $motion, highDefinition: $highDefinition, '
      'altView: $altView, seed: $seed)';
}

/// 相机：屏幕 = 世界 × [scale] + [offset]（直接取 `generationCanvasCameraProvider`）。
@immutable
class ChannelCamera {
  const ChannelCamera({required this.offset, required this.scale});

  // 原构图为 922 × 1000，832 × 1216 的竖图上方留 50，下方留 70。
  static const welcomeZoom = (1000 - 50 - 70) / 1216;

  factory ChannelCamera.welcome(Size viewport) {
    final factor = viewport.width > 0 ? viewport.width / 922 : 1.0;
    return ChannelCamera(
      offset:
          viewport.center(Offset.zero) - Offset(0, (1000 / 2 - 50) * factor),
      scale: welcomeZoom * factor,
    );
  }

  final Offset offset;
  final double scale;

  Offset worldToScreen(Offset world) => world * scale + offset;
  Offset screenToWorld(Offset screen) => (screen - offset) / scale;
  Rect visibleWorldRect(Size viewport) => Rect.fromLTWH(
    -offset.dx / scale,
    -offset.dy / scale,
    viewport.width / scale,
    viewport.height / scale,
  );

  @override
  bool operator ==(Object other) =>
      other is ChannelCamera && other.offset == offset && other.scale == scale;

  @override
  int get hashCode => Object.hash(offset, scale);
}

/// 画布上的一批（`CanvasFeedLayoutResult.groups` 里的一组，钉图板的组不要给）。
@immutable
class ChannelBatch {
  const ChannelBatch({
    required this.id,
    required this.rect,
    this.time,
    this.count = 1,
    this.pending = false,
  });

  /// 组 key（`run:<id>` / `img:<id>`）。
  final String id;

  /// 整组的世界矩形（`groupRect`）。
  final Rect rect;

  /// 这批的生成时间（组里第一张的 `createdAt`）；null = 不写时间、不参与换日。
  final DateTime? time;

  /// 组里张数（生成中含还没出的槽位）。
  final int count;

  /// 正在生成：时间刻度写“生成中”。
  final bool pending;
}

@immutable
class ChannelViewData {
  const ChannelViewData({
    required this.settings,
    required this.camera,
    this.batches = const [],
    required this.now,
    this.generating = false,
    this.pinboard,
    this.welcome = false,
    bool? mouseParallax,
    this.stageCenterX,
    this.interactiveRect,
  }) : mouseParallax = mouseParallax ?? welcome;

  final ChannelSettings settings;
  final ChannelCamera camera;

  /// 从上到下（新 → 旧，和画布一致）。
  final List<ChannelBatch> batches;

  /// “今天 / 昨天”的参照时间（接线方给 `DateTime.now()`，测试给固定值）。
  final DateTime now;

  /// 生成中：微动持续推进。
  final bool generating;

  /// 钉图板的世界矩形（有钉图时给）：这一片的装饰压暗，不和钉住的图抢。
  final Rect? pinboard;

  /// 空态：关闭中央审图走廊退暗，完整呈现视觉舞台。
  final bool welcome;

  /// 欢迎 Logo 可见时，实时世界响应鼠标移动。
  final bool mouseParallax;

  /// 视觉主舞台中心横坐标（全窗口统一背景时对齐中央画布中轴，留空则取视口中线）。
  final double? stageCenterX;

  /// 允许点击触发场景脉冲的局部区域（通常为中央画布视口，避免点击侧栏按钮时误触）。
  final Rect? interactiveRect;
}
