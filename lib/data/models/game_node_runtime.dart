import 'dart:convert';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import 'game_project.dart';
import 'text_studio/text_studio_models.dart';

/* ==========================================================================
   Static Graph & Asset Diagnostics
   ========================================================================== */

enum GameDiagnosticLevel { ok, warn, error }

class GameDiagnosticItem {
  const GameDiagnosticItem({
    required this.level,
    required this.title,
    required this.detail,
    this.nodeId,
  });

  final GameDiagnosticLevel level;
  final String title;
  final String detail;
  final String? nodeId;

  Map<String, dynamic> toJson() => {
    'level': level.name,
    'title': title,
    'detail': detail,
    if (nodeId != null) 'nodeId': nodeId,
  };
}

class GameDiagnosticReport {
  const GameDiagnosticReport(this.items);

  final List<GameDiagnosticItem> items;

  int get errorCount =>
      items.where((i) => i.level == GameDiagnosticLevel.error).length;
  int get warnCount =>
      items.where((i) => i.level == GameDiagnosticLevel.warn).length;
  int get okCount =>
      items.where((i) => i.level == GameDiagnosticLevel.ok).length;

  bool get canPublish => errorCount == 0;
}

class GameNodeDiagnostics {
  GameNodeDiagnostics._();

  static GameDiagnosticReport analyze(GameProject project) {
    final engine = project.nodeEngine;
    if (engine == null) {
      return const GameDiagnosticReport([
        GameDiagnosticItem(
          level: GameDiagnosticLevel.warn,
          title: '旧版工坊工程',
          detail: '当前项目使用 wof-game/1 结构，可在项目概览中一键升级到节点画布引擎。',
        ),
      ]);
    }

    final items = <GameDiagnosticItem>[];
    final root = engine.graph;

    if (project.title.trim().isEmpty) {
      items.add(
        const GameDiagnosticItem(
          level: GameDiagnosticLevel.error,
          title: '项目标题为空',
          detail: '发布或导出前请先填写作品名称。',
        ),
      );
    }

    // 1. Entry triggers (input, clock, or interactive UI with outgoing exec)
    final hasEntry = root.nodes.any(
      (n) =>
          n.kind == NodePrimitiveKind.input ||
          n.kind == NodePrimitiveKind.clock ||
          (n.kind == NodePrimitiveKind.ui &&
              root.edges.any(
                (e) => e.fromNode == n.id && e.dtype == NodePortType.exec,
              )),
    );
    if (hasEntry) {
      items.add(
        const GameDiagnosticItem(
          level: GameDiagnosticLevel.ok,
          title: '触发入口完整',
          detail: '主图包含交互输入或回合时钟入口，可响应玩家操作。',
        ),
      );
    } else {
      items.add(
        const GameDiagnosticItem(
          level: GameDiagnosticLevel.error,
          title: '缺少输入或时钟入口',
          detail: '请在节点画布中添加「交互输入」或「回合 / 局部时钟」节点。',
        ),
      );
    }

    // 2. Output renderers
    final hasRenderer = root.nodes.any(
      (n) =>
          n.kind == NodePrimitiveKind.stage ||
          n.kind == NodePrimitiveKind.canvas ||
          n.kind == NodePrimitiveKind.ui,
    );
    if (hasRenderer) {
      items.add(
        const GameDiagnosticItem(
          level: GameDiagnosticLevel.ok,
          title: '画面输出通道就绪',
          detail: '已挂载 5 层舞台、2D 网格画布或轻量 UI 节点。',
        ),
      );
    } else {
      items.add(
        const GameDiagnosticItem(
          level: GameDiagnosticLevel.warn,
          title: '未挂载可视化输出节点',
          detail: '建议添加「5 层舞台与 4 轨声场」「2D 画布」或「轻量 UI」节点呈现运行态。',
        ),
      );
    }

    // 3. Recursive edge & port dtype check + JS syntax check + orphan detection
    var totalEdges = 0;
    var badEdges = 0;
    void inspectGraph(GameNodeGraph g, String scope) {
      final connected = <String>{};
      for (final edge in g.edges) {
        totalEdges++;
        final fn = g.nodeById(edge.fromNode);
        final tn = g.nodeById(edge.toNode);
        if (fn == null || tn == null) {
          badEdges++;
          items.add(
            GameDiagnosticItem(
              level: GameDiagnosticLevel.error,
              title: '断连边 ($scope)',
              detail: '连线 ${edge.id} 指向不存在的节点。',
            ),
          );
          continue;
        }
        connected.add(fn.id);
        connected.add(tn.id);
        final op = fn.kind.port(edge.fromPort, output: true);
        final ip = tn.kind.port(edge.toPort, output: false);
        if (op == null || ip == null || op.type != ip.type) {
          badEdges++;
          items.add(
            GameDiagnosticItem(
              level: GameDiagnosticLevel.error,
              title: '端口类型不匹配 ($scope)',
              detail:
                  '${fn.title}.${edge.fromPort} -> ${tn.title}.${edge.toPort} 端口类型不一致。',
              nodeId: fn.id,
            ),
          );
        }
      }

      if (g.nodes.length > 1) {
        for (final node in g.nodes) {
          if (!connected.contains(node.id)) {
            items.add(
              GameDiagnosticItem(
                level: GameDiagnosticLevel.warn,
                title: '孤立节点：${node.title}',
                detail: '位于 $scope，尚未与任何端口连线，运行时不会被触发。',
                nodeId: node.id,
              ),
            );
          }
        }
      }

      for (final node in g.nodes) {
        if (node.kind == NodePrimitiveKind.script) {
          final syntaxErr = _checkJsBrackets(node.code);
          if (syntaxErr != null) {
            items.add(
              GameDiagnosticItem(
                level: GameDiagnosticLevel.error,
                title: 'JS 节点语法异常：${node.title}',
                detail: syntaxErr,
                nodeId: node.id,
              ),
            );
          }
        }
        if (node.kind == NodePrimitiveKind.subgraph && node.internal != null) {
          inspectGraph(node.internal!, '子图 ${node.title}');
        }
      }
    }

    inspectGraph(root, '主图');
    if (badEdges == 0) {
      items.add(
        GameDiagnosticItem(
          level: GameDiagnosticLevel.ok,
          title: '端口连线校验通过',
          detail: '共检查 $totalEdges 条有向连线（含钻入子图），信号类型完全匹配。',
        ),
      );
    }

    // 4. Script line & choice integrity for Galgame / story projects
    if (engine.assets.scriptLines.isNotEmpty) {
      final lineIds = {for (final l in engine.assets.scriptLines) l.id};
      var brokenLinks = 0;
      var endingCount = 0;
      for (final line in engine.assets.scriptLines) {
        if (line.isEnding) endingCount++;
        if (line.nextLineId != null &&
            line.nextLineId!.isNotEmpty &&
            !lineIds.contains(line.nextLineId)) {
          brokenLinks++;
          items.add(
            GameDiagnosticItem(
              level: GameDiagnosticLevel.error,
              title: '段落跳转悬空：${line.id}',
              detail: '下一段落「${line.nextLineId}」不存在。',
            ),
          );
        }
        for (final c in line.choices) {
          if (c.nextLineId.isNotEmpty && !lineIds.contains(c.nextLineId)) {
            brokenLinks++;
            items.add(
              GameDiagnosticItem(
                level: GameDiagnosticLevel.error,
                title: '分支选项目标缺失：${line.id}',
                detail: '选项「${c.label}」指向的段落「${c.nextLineId}」不存在。',
              ),
            );
          }
        }
      }
      if (brokenLinks == 0) {
        items.add(
          GameDiagnosticItem(
            level: GameDiagnosticLevel.ok,
            title: '剧情台本链接完整',
            detail:
                '共 ${engine.assets.scriptLines.length} 个分镜段落，包含 $endingCount 个结局节点。',
          ),
        );
      }
    }

    // 5. Worldbook & RP bridge readiness
    final loreCount = project.world?.entries.length ?? 0;
    items.add(
      GameDiagnosticItem(
        level: GameDiagnosticLevel.ok,
        title: '资产与世界书就绪',
        detail:
            '角色 ${engine.assets.chars.length} · 场景 ${engine.assets.scenes.length} · 数据表 ${engine.assets.tables.length} · 世界书词条 $loreCount · RP 挂载子图 ${engine.rpMountedSubgraphs.length} 个。',
      ),
    );

    return GameDiagnosticReport(items);
  }

  static String? _checkJsBrackets(String code) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return null;
    final stack = <String>[];
    var inSingle = false;
    var inDouble = false;
    var escaped = false;
    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == '\\') {
        escaped = true;
        continue;
      }
      if (!inDouble && ch == '\'') {
        inSingle = !inSingle;
        continue;
      }
      if (!inSingle && ch == '"') {
        inDouble = !inDouble;
        continue;
      }
      if (inSingle || inDouble) continue;
      if (ch == '{' || ch == '(' || ch == '[') {
        stack.add(ch);
      } else if (ch == '}' || ch == ')' || ch == ']') {
        if (stack.isEmpty) return '多余的闭合符号 "$ch"';
        final top = stack.removeLast();
        final ok =
            (top == '{' && ch == '}') ||
            (top == '(' && ch == ')') ||
            (top == '[' && ch == ']');
        if (!ok) return '括号不匹配："$top" 与 "$ch"';
      }
    }
    if (inSingle || inDouble) return '存在未闭合的字符串引号';
    if (stack.isNotEmpty) return '存在未闭合的 "${stack.last}"';
    return null;
  }
}

/* ==========================================================================
   Worldbook Live Keyword Trigger Helper
   ========================================================================== */

class GameWorldMatcher {
  GameWorldMatcher._();

  static List<TextLorebookEntry> match(GameWorld? world, String text) {
    if (world == null || world.entries.isEmpty) return const [];
    final lower = text.toLowerCase();
    final hits = <TextLorebookEntry>[];
    for (final e in world.entries) {
      if (!e.enabled) continue;
      if (e.triggerMode == LorebookTriggerMode.constant || e.keys.isEmpty) {
        hits.add(e);
        continue;
      }
      final matched = e.keys.any(
        (k) => k.trim().isNotEmpty && lower.contains(k.trim().toLowerCase()),
      );
      if (matched) hits.add(e);
    }
    return hits;
  }
}

/* ==========================================================================
   SLG & TRPG Runtime Structures
   ========================================================================== */

enum SlgTerrain {
  plain('plain', '雪原', 1, 0),
  forest('forest', '霜林', 2, 2),
  road('road', '军道', 1, 0),
  mountain('mountain', '绝壁', 99, 4),
  fort('fort', '据点', 1, 3);

  const SlgTerrain(this.id, this.label, this.moveCost, this.defBonus);
  final String id;
  final String label;
  final int moveCost;
  final int defBonus;
}

class SlgUnit {
  SlgUnit({
    required this.id,
    required this.name,
    required this.team,
    required this.r,
    required this.c,
    required this.hp,
    required this.maxHp,
    required this.atk,
    required this.def,
    required this.move,
    required this.range,
    this.acted = false,
    this.artwork = '',
  });

  final String id;
  final String name;
  final String team; // 'ally' | 'enemy'
  int r;
  int c;
  int hp;
  final int maxHp;
  int atk;
  int def;
  final int move;
  final int range;
  bool acted;
  final String artwork;

  bool get alive => hp > 0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'r': r,
    'c': c,
    'hp': hp,
    'atk': atk,
    'acted': acted,
  };
}

class TrpgCard {
  TrpgCard({
    required this.id,
    required this.tab,
    required this.name,
    required this.desc,
    required this.bonus,
    this.silverCost = 0,
    this.staminaCost = 0,
    this.buyPrice = 0,
    this.owned = true,
    this.icon = '',
  });

  final String id;
  final String tab; // 'strategy' | 'skill' | 'shop'
  final String name;
  final String desc;
  final int bonus;
  final int silverCost;
  final int staminaCost;
  final int buyPrice;
  bool owned;
  final String icon;
}

class GameExecutionLog {
  const GameExecutionLog({
    required this.text,
    this.tone = 'info',
    this.timestamp = '',
  });

  final String text;
  final String tone; // 'info' | 'ok' | 'warn' | 'accent'
  final String timestamp;
}

class GameSignalPulse {
  const GameSignalPulse({
    this.nodeIds = const {},
    this.edgeIds = const {},
    this.seq = 0,
  });

  final Set<String> nodeIds;
  final Set<String> edgeIds;
  final int seq;
}

/* ==========================================================================
   Deterministic Multi-Genre Node Engine Runtime Session
   ========================================================================== */

class GameNodeSession {
  GameNodeSession(this.project) {
    _resetForGenre(recordInitialWorldline: engine.worldlines.isEmpty);
  }

  final GameProject project;
  GameNodeEngine get engine => project.nodeEngine!;

  int _rngStep = 0;
  int _pulseSeq = 0;
  GameSignalPulse lastPulse = const GameSignalPulse();
  final List<GameExecutionLog> logs = [];

  // ---- Galgame State ----
  String galLineId = '';
  final Map<String, num> galResources = {};
  final Map<String, bool> galFlags = {};
  final List<({String lineId, String speaker, String text})> galBacklog = [];
  Map<String, dynamic>? galQuickSaveSlot;
  bool galQteActive = false;
  String? galQteResult; // 'win' | 'miss'
  bool galAuto = false;
  bool galSkip = false;
  bool galHideUi = false;

  // ---- SLG State (7x5 Grid) ----
  static const int slgRows = 5;
  static const int slgCols = 7;
  late List<List<SlgTerrain>> slgTerrain;
  final List<SlgUnit> slgUnits = [];
  int slgTurn = 1;
  int slgGold = 120;
  int slgFood = 64;
  int slgMorale = 84;
  String? slgSelectedUnitId;
  bool slgBlizzardOn = false;
  String? slgOutcome; // 'victory' | 'defeat'

  // ---- AVG State ----
  double avgRadioMhz = 91.2;
  bool avgLocked = false;
  bool avgDrawerSearched = false;
  bool avgTruthUnlocked = false;
  int avgSanity = 82;
  final Set<String> avgClues = {'clue_rulebook'};

  // ---- TRPG State ----
  int trpgSilver = 120;
  int trpgStamina = 10;
  int trpgTrust = 55;
  int trpgDc = 14;
  final List<String> trpgStagedCardIds = [];
  final List<TrpgCard> trpgCards = [];
  TextRollCheckResult? trpgLastRoll;
  String trpgNarrative =
      '商队停泊在月潮浅湾的旧灯塔下，雾气中走来一名提着青铜灯的渡口税官。勾选策略手牌或技能卡以调整胜率，再掷出 1d20 检定。';

  math.Random _nextRandom() {
    _rngStep++;
    return math.Random(engine.runtimeSeed ^ (_rngStep * 2654435761));
  }

  void _log(String text, {String tone = 'info'}) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    logs.insert(0, GameExecutionLog(text: text, tone: tone, timestamp: ts));
    if (logs.length > 48) logs.removeRange(48, logs.length);
  }

  void pulseKinds(Set<NodePrimitiveKind> kinds, {Set<String> extraNodeIds = const {}}) {
    final ids = <String>{...extraNodeIds};
    for (final n in engine.graph.nodes) {
      if (kinds.contains(n.kind)) ids.add(n.id);
    }
    final edges = <String>{};
    for (final e in engine.graph.edges) {
      if (ids.contains(e.fromNode) && ids.contains(e.toNode)) {
        edges.add(e.id);
      } else if (ids.contains(e.fromNode)) {
        edges.add(e.id);
      }
    }
    _pulseSeq++;
    lastPulse = GameSignalPulse(nodeIds: ids, edgeIds: edges, seq: _pulseSeq);
  }

  void _resetForGenre({bool recordInitialWorldline = false}) {
    _rngStep = 0;
    logs.clear();
    switch (engine.genre) {
      case GameGenrePreset.gal:
      case GameGenrePreset.custom:
        _initGal(recordRoot: recordInitialWorldline);
      case GameGenrePreset.slg:
        _initSlg(recordRoot: recordInitialWorldline);
      case GameGenrePreset.avg:
        _initAvg(recordRoot: recordInitialWorldline);
      case GameGenrePreset.trpg:
        _initTrpg(recordRoot: recordInitialWorldline);
    }
  }

  /* ========================================================================
     Galgame Runtime
     ======================================================================== */

  void _initGal({bool recordRoot = false, bool resetToFirst = false}) {
    galResources
      ..clear()
      ..addAll(engine.initialResources);
    galResources.putIfAbsent('affinity', () => 56);
    galResources.putIfAbsent('resolve', () => 40);
    galResources.putIfAbsent('sakura', () => 1);
    galFlags.clear();
    galBacklog.clear();
    galQteActive = false;
    galQteResult = null;
    galAuto = false;
    galSkip = false;
    galHideUi = false;

    final firstLine = engine.assets.scriptLines.firstOrNull;
    galLineId = !resetToFirst &&
            engine.activeLineId.isNotEmpty &&
            engine.assets.lineById(engine.activeLineId) != null
        ? engine.activeLineId
        : (firstLine?.id ?? '');
    if (galLineId.isNotEmpty) {
      engine.activeLineId = galLineId;
      _onEnterGalLine(currentGalLine);
    }
    if (recordRoot && engine.worldlines.isEmpty) {
      recordWorldline(
        title: currentGalLine?.title ?? '序章起点',
        tag: '起点',
        summary: '好感 ${galResources['affinity']} · 决心 ${galResources['resolve']}',
      );
    }
    _log('舞台运行态已初始化 · 当前段落 ${galLineId.isEmpty ? "空白" : galLineId}');
  }

  GameScriptLine? get currentGalLine =>
      engine.assets.lineById(galLineId) ?? engine.assets.scriptLines.firstOrNull;

  void _onEnterGalLine(GameScriptLine? line) {
    if (line == null) return;
    engine.activeLineId = line.id;
    engine.persistent.seenLines.add(line.id);
    if (line.cgUnlock != null && line.cgUnlock!.isNotEmpty) {
      engine.persistent.unlockedCgs.add(line.cgUnlock!);
      _log('解锁跨周目 CG：${line.cgUnlock}', tone: 'accent');
    }
    if (line.isEnding) {
      engine.persistent.endings.add(line.endingTitle!);
      _log('达成结局：${line.endingTitle}', tone: 'ok');
    }
    if (line.text.isNotEmpty) {
      final alreadyTop =
          galBacklog.isNotEmpty && galBacklog.last.lineId == line.id;
      if (!alreadyTop) {
        galBacklog.add((
          lineId: line.id,
          speaker: line.speaker,
          text: line.text,
        ));
      }
    }
    // Sync stage lab preview backdrop for seamless stage continuity
    if (line.bg.isNotEmpty) {
      engine.stageLab.bg = line.bg;
      engine.stageLab.ambient = line.ambient;
      engine.stageLab.bgTransition = line.bgTransition;
    }
  }

  int _evalGalSakuraJsBonus() {
    for (final node in engine.graph.nodes) {
      if (node.kind == NodePrimitiveKind.script &&
          node.hook == 'gal_sakura_bonus') {
        final match = RegExp(
          r'affinityBonus\s*:\s*(\d+)',
        ).firstMatch(node.code);
        if (match != null) {
          return int.tryParse(match.group(1)!) ?? 2;
        }
        return node.code.trim().isEmpty ? 0 : 2;
      }
    }
    return 0;
  }

  void galAdvance() {
    final line = currentGalLine;
    if (line == null) return;
    if (line.triggerQte && galQteResult == null) {
      galQteActive = true;
      pulseKinds({NodePrimitiveKind.clock, NodePrimitiveKind.subgraph});
      _log('触发局部 60fps QTE 节点：在绿区 40%~64% 内按下判定！', tone: 'accent');
      return;
    }
    if (line.choices.isNotEmpty) {
      _log('当前段落存在分支选项，请选择一条剧情路线。', tone: 'warn');
      return;
    }
    if (line.nextLineId != null && line.nextLineId!.isNotEmpty) {
      galLineId = line.nextLineId!;
      _onEnterGalLine(currentGalLine);
      pulseKinds({
        NodePrimitiveKind.input,
        NodePrimitiveKind.subgraph,
        NodePrimitiveKind.stage,
      });
      _log('推进至段落 ${currentGalLine?.id} · ${currentGalLine?.title}');
    }
  }

  bool galChoose(int index) {
    final line = currentGalLine;
    if (line == null || index < 0 || index >= line.choices.length) return false;
    final choice = line.choices[index];
    if (!choice.isAvailable(galResources, galFlags)) {
      _log('未满足分支条件：${choice.reqText.isEmpty ? "条件不足" : choice.reqText}', tone: 'warn');
      return false;
    }
    for (final e in choice.delta.entries) {
      galResources[e.key] = (galResources[e.key] ?? 0) + e.value;
    }
    final jsBonus = _evalGalSakuraJsBonus();
    if (jsBonus > 0 && choice.delta.containsKey('affinity')) {
      galResources['affinity'] = (galResources['affinity'] ?? 0) + jsBonus;
      _log('自定义 JS 节点 [gal_sakura_bonus] 生效：额外好感 +$jsBonus', tone: 'accent');
    }
    if (choice.setFlag != null && choice.setFlag!.isNotEmpty) {
      galFlags[choice.setFlag!] = true;
    }
    galLineId = choice.nextLineId;
    _onEnterGalLine(currentGalLine);

    final nextLine = currentGalLine;
    recordWorldline(
      title: choice.wlTitle.isNotEmpty ? choice.wlTitle : choice.label,
      tag: nextLine?.isEnding == true
          ? '结局'
          : (choice.tag.isNotEmpty ? choice.tag : '分叉'),
      summary:
          '段落 $galLineId · 好感 ${galResources['affinity']} · 决心 ${galResources['resolve']}',
    );
    pulseKinds({
      NodePrimitiveKind.input,
      NodePrimitiveKind.branch,
      NodePrimitiveKind.mutate,
      NodePrimitiveKind.stage,
      NodePrimitiveKind.script,
    });
    _log('选择「${choice.label}」 -> 进入 $galLineId', tone: 'ok');
    return true;
  }

  bool galResolveQte(double cursorPercent) {
    final hit = cursorPercent >= 40.0 && cursorPercent <= 64.0;
    galQteActive = false;
    galQteResult = hit ? 'win' : 'miss';
    if (hit) {
      galResources['affinity'] = (galResources['affinity'] ?? 0) + 10;
      galResources['resolve'] = (galResources['resolve'] ?? 0) + 8;
      galFlags['qte_win'] = true;
      recordWorldline(
        title: 'QTE 精准接住伞柄 (${cursorPercent.toStringAsFixed(0)}%)',
        tag: 'QTE 命中',
        summary: '好感 +10 · 决心 +8 · 解锁真结局资格',
      );
      _log(
        '局部 QTE 命中 (${cursorPercent.toStringAsFixed(1)}%)：单次确定性事务回写 好感+10 决心+8',
        tone: 'ok',
      );
    } else {
      galResources['resolve'] = (galResources['resolve'] ?? 0) + 2;
      recordWorldline(
        title: 'QTE 错失时机 (${cursorPercent.toStringAsFixed(0)}%)',
        tag: 'QTE 偏移',
        summary: '决心 +2 · 维持常规路线',
      );
      _log(
        '局部 QTE 未命中 (${cursorPercent.toStringAsFixed(1)}%)：决心 +2',
        tone: 'warn',
      );
    }
    pulseKinds({
      NodePrimitiveKind.clock,
      NodePrimitiveKind.branch,
      NodePrimitiveKind.mutate,
      NodePrimitiveKind.subgraph,
    });
    return hit;
  }

  void galStartAt(String lineId) {
    if (engine.assets.lineById(lineId) == null) return;
    galLineId = lineId;
    galQteActive = false;
    _onEnterGalLine(currentGalLine);
    pulseKinds({NodePrimitiveKind.stage, NodePrimitiveKind.input});
    _log('从段落 $lineId 启动试玩');
  }

  void galQuickSave() {
    galQuickSaveSlot = _captureSnapshot();
    _log('已写入快速存档 Q.Save ($galLineId)', tone: 'ok');
  }

  bool galQuickLoad() {
    if (galQuickSaveSlot == null) {
      _log('尚无快速存档可读取', tone: 'warn');
      return false;
    }
    _restoreSnapshot(galQuickSaveSlot!);
    _log('已读取快速存档 Q.Load -> 回到 $galLineId', tone: 'ok');
    return true;
  }

  void galRestart() {
    _initGal(recordRoot: false, resetToFirst: true);
    _log('已重开当前周目（跨周目已读/CG/结局已保留）');
  }

  /* ========================================================================
     SLG 7x5 Tactical Grid Runtime
     ======================================================================== */

  void _initSlg({bool recordRoot = false}) {
    slgTurn = 1;
    slgGold = (engine.initialResources['gold'] ?? 120).toInt();
    slgFood = (engine.initialResources['food'] ?? 64).toInt();
    slgMorale = (engine.initialResources['morale'] ?? 84).toInt();
    slgSelectedUnitId = null;
    slgBlizzardOn = false;
    slgOutcome = null;

    slgTerrain = [
      [
        SlgTerrain.plain,
        SlgTerrain.forest,
        SlgTerrain.road,
        SlgTerrain.fort,
        SlgTerrain.road,
        SlgTerrain.forest,
        SlgTerrain.plain,
      ],
      [
        SlgTerrain.road,
        SlgTerrain.plain,
        SlgTerrain.mountain,
        SlgTerrain.road,
        SlgTerrain.plain,
        SlgTerrain.plain,
        SlgTerrain.fort,
      ],
      [
        SlgTerrain.fort,
        SlgTerrain.road,
        SlgTerrain.road,
        SlgTerrain.road,
        SlgTerrain.road,
        SlgTerrain.forest,
        SlgTerrain.plain,
      ],
      [
        SlgTerrain.plain,
        SlgTerrain.forest,
        SlgTerrain.plain,
        SlgTerrain.mountain,
        SlgTerrain.road,
        SlgTerrain.plain,
        SlgTerrain.road,
      ],
      [
        SlgTerrain.plain,
        SlgTerrain.plain,
        SlgTerrain.fort,
        SlgTerrain.road,
        SlgTerrain.forest,
        SlgTerrain.plain,
        SlgTerrain.plain,
      ],
    ];

    slgUnits
      ..clear()
      ..addAll([
        SlgUnit(
          id: 'u_lin',
          name: '霜港重盾',
          team: 'ally',
          r: 2,
          c: 0,
          hp: 32,
          maxHp: 32,
          atk: 11,
          def: 5,
          move: 2,
          range: 1,
          artwork: 'assets/works/lin.png',
        ),
        SlgUnit(
          id: 'u_xiu',
          name: '雪鸮游骑',
          team: 'ally',
          r: 4,
          c: 1,
          hp: 24,
          maxHp: 24,
          atk: 13,
          def: 3,
          move: 3,
          range: 1,
          artwork: 'assets/works/xiu.png',
        ),
        SlgUnit(
          id: 'u_yan',
          name: '灯塔长弓',
          team: 'ally',
          r: 1,
          c: 1,
          hp: 20,
          maxHp: 20,
          atk: 12,
          def: 2,
          move: 2,
          range: 2,
          artwork: 'assets/works/yan.png',
        ),
        SlgUnit(
          id: 'e_vanguard',
          name: '海狼先锋',
          team: 'enemy',
          r: 1,
          c: 5,
          hp: 26,
          maxHp: 26,
          atk: 10,
          def: 4,
          move: 2,
          range: 1,
        ),
        SlgUnit(
          id: 'e_raider',
          name: '寒潮劫掠者',
          team: 'enemy',
          r: 3,
          c: 5,
          hp: 22,
          maxHp: 22,
          atk: 11,
          def: 3,
          move: 3,
          range: 1,
        ),
        SlgUnit(
          id: 'e_captain',
          name: '冰帆船长',
          team: 'enemy',
          r: 1,
          c: 6,
          hp: 30,
          maxHp: 30,
          atk: 13,
          def: 5,
          move: 2,
          range: 1,
        ),
      ]);
    syncFromAssetTables();

    if (recordRoot && engine.worldlines.isEmpty) {
      recordWorldline(
        title: '第 1 回合 · 霜港布阵',
        tag: '起点',
        summary: '军费 $slgGold · 粮草 $slgFood · 士气 $slgMorale',
      );
    }
    _log('SLG 7x5 战术棋盘已就绪 · 点击蓝方单位移动或进攻');
  }

  /// Live-syncs `table:units` numeric ATK edits directly into the running SLG board.
  void syncFromAssetTables() {
    final unitTable = engine.assets.tables
        .where((t) => t.id == 'table:units')
        .firstOrNull;
    if (unitTable != null) {
      for (final row in unitTable.rows) {
        final unit = slgUnits
            .where((u) => u.id == row.refId || u.id == row.id)
            .firstOrNull;
        if (unit != null && row.numValue > 0) {
          unit.atk = row.numValue.toInt();
        }
      }
    }
  }

  SlgUnit? slgUnitAt(int r, int c) =>
      slgUnits.where((u) => u.alive && u.r == r && u.c == c).firstOrNull;

  SlgUnit? get slgSelectedUnit => slgSelectedUnitId == null
      ? null
      : slgUnits.where((u) => u.id == slgSelectedUnitId && u.alive).firstOrNull;

  Set<(int, int)> slgReachableTiles(SlgUnit unit) {
    if (unit.acted || unit.team != 'ally') return const {};
    final maxSteps = slgBlizzardOn ? math.max(1, unit.move - 1) : unit.move;
    final best = <(int, int), int>{(unit.r, unit.c): 0};
    final queue = <(int, int, int)>[(unit.r, unit.c, 0)];
    final result = <(int, int)>{};
    const dirs = [(-1, 0), (1, 0), (0, -1), (0, 1)];
    while (queue.isNotEmpty) {
      final (r, c, cost) = queue.removeAt(0);
      for (final (dr, dc) in dirs) {
        final nr = r + dr;
        final nc = c + dc;
        if (nr < 0 || nr >= slgRows || nc < 0 || nc >= slgCols) continue;
        final terrain = slgTerrain[nr][nc];
        if (terrain == SlgTerrain.mountain) continue;
        final occ = slgUnitAt(nr, nc);
        if (occ != null && occ.team != unit.team) continue;
        final nextCost = cost + terrain.moveCost;
        if (nextCost > maxSteps) continue;
        final prev = best[(nr, nc)];
        if (prev == null || nextCost < prev) {
          best[(nr, nc)] = nextCost;
          queue.add((nr, nc, nextCost));
          if (occ == null) result.add((nr, nc));
        }
      }
    }
    return result;
  }

  Set<(int, int)> slgAttackableTiles(SlgUnit unit) {
    if (unit.acted || unit.team != 'ally') return const {};
    final targets = <(int, int)>{};
    for (final foe in slgUnits) {
      if (!foe.alive || foe.team == unit.team) continue;
      final dist = (foe.r - unit.r).abs() + (foe.c - unit.c).abs();
      if (dist <= unit.range) targets.add((foe.r, foe.c));
    }
    return targets;
  }

  void slgSelectTile(int r, int c) {
    if (slgOutcome != null) return;
    syncFromAssetTables();
    final clicked = slgUnitAt(r, c);
    final selected = slgSelectedUnit;

    if (selected != null && !selected.acted) {
      final atkTiles = slgAttackableTiles(selected);
      if (clicked != null &&
          clicked.team == 'enemy' &&
          atkTiles.contains((r, c))) {
        final terrainDef = slgTerrain[r][c].defBonus;
        final dmg = math.max(3, selected.atk - (clicked.def + terrainDef) ~/ 2);
        clicked.hp = math.max(0, clicked.hp - dmg);
        selected.acted = true;
        slgSelectedUnitId = null;
        if (clicked.hp == 0) {
          slgMorale = (slgMorale + 6).clamp(0, 100);
          _log('${selected.name} 击溃 ${clicked.name} (-$dmg HP)，士气 +6！', tone: 'ok');
          recordWorldline(
            title: 'T$slgTurn 击溃 ${clicked.name}',
            tag: '战果',
            summary: '军费 $slgGold · 士气 $slgMorale',
          );
        } else {
          _log('${selected.name} 攻击 ${clicked.name}，造成 $dmg 点伤害 (剩余 ${clicked.hp} HP)', tone: 'accent');
        }
        _checkSlgOutcome();
        pulseKinds({
          NodePrimitiveKind.canvas,
          NodePrimitiveKind.mutate,
          NodePrimitiveKind.state,
        });
        return;
      }

      final moveTiles = slgReachableTiles(selected);
      if (clicked == null && moveTiles.contains((r, c))) {
        selected.r = r;
        selected.c = c;
        selected.acted = true;
        slgSelectedUnitId = null;
        final t = slgTerrain[r][c];
        if (t == SlgTerrain.fort) {
          slgGold += 15;
          _log('${selected.name} 进驻据点 ($r,$c)，缴获军费 +15', tone: 'ok');
          recordWorldline(
            title: 'T$slgTurn 占领据点 ($r,$c)',
            tag: '据点',
            summary: '军费 $slgGold · 粮草 $slgFood',
          );
        } else {
          _log('${selected.name} 移动至 ${t.label} ($r,$c)');
        }
        pulseKinds({NodePrimitiveKind.canvas, NodePrimitiveKind.mutate});
        return;
      }
    }

    if (clicked != null && clicked.team == 'ally' && !clicked.acted) {
      slgSelectedUnitId = clicked.id;
      pulseKinds({NodePrimitiveKind.input, NodePrimitiveKind.canvas});
      _log('选中 ${clicked.name} (ATK ${clicked.atk} · MOV ${clicked.move} · RNG ${clicked.range})');
    } else {
      slgSelectedUnitId = null;
    }
  }

  bool _hasActiveBlizzardJsHook() {
    for (final n in engine.graph.nodes) {
      if (n.kind == NodePrimitiveKind.script && n.hook == 'slg_blizzard') {
        return n.code.trim().isNotEmpty && !n.code.contains('disabled: true');
      }
    }
    return false;
  }

  void slgEndTurn() {
    if (slgOutcome != null) return;
    syncFromAssetTables();

    // 1. Subgraph: Fort economy settlement
    var allyForts = 0;
    for (final u in slgUnits) {
      if (u.alive &&
          u.team == 'ally' &&
          slgTerrain[u.r][u.c] == SlgTerrain.fort) {
        allyForts++;
      }
    }
    final goldGain = 18 + allyForts * 12;
    final foodDelta = allyForts * 6 - 4;
    slgGold += goldGain;
    slgFood = math.max(0, slgFood + foodDelta);
    if (slgFood < 20) {
      slgMorale = math.max(0, slgMorale - 8);
    }

    // 2. Custom JS Hook: Blizzard weather every even turn
    slgBlizzardOn = _hasActiveBlizzardJsHook() && (slgTurn % 2 == 1);

    // 3. Deterministic Enemy AI
    final allies = slgUnits.where((u) => u.alive && u.team == 'ally').toList();
    for (final foe in slgUnits.where((u) => u.alive && u.team == 'enemy')) {
      if (allies.isEmpty) break;
      allies.sort((a, b) {
        final da = (a.r - foe.r).abs() + (a.c - foe.c).abs();
        final db = (b.r - foe.r).abs() + (b.c - foe.c).abs();
        return da.compareTo(db);
      });
      final target = allies.first;
      var dist = (target.r - foe.r).abs() + (target.c - foe.c).abs();
      if (dist > foe.range) {
        final dr = (target.r - foe.r).sign;
        final dc = (target.c - foe.c).sign;
        final candidates = [
          if (dc != 0) (foe.r, foe.c + dc),
          if (dr != 0) (foe.r + dr, foe.c),
        ];
        for (final (nr, nc) in candidates) {
          if (nr >= 0 &&
              nr < slgRows &&
              nc >= 0 &&
              nc < slgCols &&
              slgTerrain[nr][nc] != SlgTerrain.mountain &&
              slgUnitAt(nr, nc) == null) {
            foe.r = nr;
            foe.c = nc;
            break;
          }
        }
        dist = (target.r - foe.r).abs() + (target.c - foe.c).abs();
      }
      if (dist <= foe.range && target.alive) {
        final dmg = math.max(
          2,
          foe.atk - (target.def + slgTerrain[target.r][target.c].defBonus) ~/ 2,
        );
        target.hp = math.max(0, target.hp - dmg);
        _log('敌军 ${foe.name} 反击 ${target.name} (-$dmg HP)', tone: 'warn');
      }
    }

    for (final u in slgUnits) {
      u.acted = false;
    }
    slgSelectedUnitId = null;
    slgTurn++;
    _checkSlgOutcome();

    recordWorldline(
      title: '第 $slgTurn 回合结算',
      tag: slgBlizzardOn ? '暴雪回合' : '回合推进',
      summary: '军费 $slgGold (+$goldGain) · 粮草 $slgFood · 士气 $slgMorale',
    );
    pulseKinds({
      NodePrimitiveKind.clock,
      NodePrimitiveKind.subgraph,
      NodePrimitiveKind.script,
      NodePrimitiveKind.mutate,
      NodePrimitiveKind.canvas,
    });
    _log(
      '第 $slgTurn 回合开始：据点产收 +$goldGain 军费${slgBlizzardOn ? " · [JS 暴雪钩子] 移动力 -1" : ""}',
      tone: 'ok',
    );
  }

  void _checkSlgOutcome() {
    final anyEnemy = slgUnits.any((u) => u.alive && u.team == 'enemy');
    final anyAlly = slgUnits.any((u) => u.alive && u.team == 'ally');
    if (!anyEnemy) {
      slgOutcome = 'victory';
      engine.persistent.endings.add('霜港大捷 · 海岸线收复');
      _log('战斗胜利：已肃清全部海狼部队！', tone: 'ok');
    } else if (!anyAlly) {
      slgOutcome = 'defeat';
      _log('战线失守：我方部队全员撤退，可从分支世界线回溯重演。', tone: 'warn');
    }
  }

  void slgReset() {
    _initSlg(recordRoot: false);
    _log('已重置 7x5 战术战局');
  }

  /* ========================================================================
     AVG Mystery Radio & Clue Deduction Runtime
     ======================================================================== */

  double get avgTargetMhz =>
      (engine.customState['avgTargetMhz'] as num? ?? 96.4).toDouble();

  set avgTargetMhz(double value) {
    engine.customState['avgTargetMhz'] = double.parse(value.toStringAsFixed(1));
  }

  void _initAvg({bool recordRoot = false}) {
    avgRadioMhz = 91.2;
    avgLocked = false;
    avgDrawerSearched = false;
    avgTruthUnlocked = false;
    avgSanity = (engine.initialResources['sanity'] ?? 82).toInt();
    avgClues
      ..clear()
      ..add('clue_rulebook');
    if (recordRoot && engine.worldlines.isEmpty) {
      recordWorldline(
        title: '00:12 值班室接班',
        tag: '起点',
        summary: '频道 ${avgRadioMhz.toStringAsFixed(1)} MHz · 理智 $avgSanity',
      );
    }
    _log('悬疑 AVG 值班室运行态已初始化 · 目标频道 ${avgTargetMhz.toStringAsFixed(1)} MHz');
  }

  void avgSetFrequency(double mhz) {
    avgRadioMhz = double.parse(mhz.clamp(88.0, 108.0).toStringAsFixed(1));
    final lockedNow = (avgRadioMhz - avgTargetMhz).abs() <= 0.41;
    if (lockedNow && !avgLocked) {
      avgLocked = true;
      avgClues.add('clue_freq');
      recordWorldline(
        title: '锁定异常频段 ${avgRadioMhz.toStringAsFixed(1)} MHz',
        tag: '关键线索',
        summary: '收音杂音消除，传来前任管理员录音',
      );
      _log(
        '频率锁定 ${avgRadioMhz.toStringAsFixed(1)} MHz！已获得线索「异常频段录音」',
        tone: 'ok',
      );
    }
    pulseKinds({
      NodePrimitiveKind.ui,
      NodePrimitiveKind.branch,
      NodePrimitiveKind.stage,
    });
  }

  void avgSearchDrawer() {
    if (avgDrawerSearched) {
      _log('值班抽屉已经搜查完毕。');
      return;
    }
    avgDrawerSearched = true;
    avgSanity = math.max(10, avgSanity - 6);
    avgClues.addAll(['clue_key', 'clue_log']);
    recordWorldline(
      title: '搜查暗格抽屉',
      tag: '证物',
      summary: '取得旧铜匙与撕毁的值班页 · 理智 $avgSanity',
    );
    pulseKinds({NodePrimitiveKind.input, NodePrimitiveKind.mutate});
    _log('搜查暗格成功：获得「旧铜匙」与「失踪值班页」(理智 -6)', tone: 'ok');
  }

  bool avgDeduce() {
    if (!avgLocked || !avgDrawerSearched) {
      _log('推理条件不足：请先锁定目标收音频段并搜查值班室抽屉。', tone: 'warn');
      pulseKinds({NodePrimitiveKind.subgraph, NodePrimitiveKind.branch});
      return false;
    }
    avgTruthUnlocked = true;
    engine.persistent.unlockedCgs.add('cg_avg_truth');
    engine.persistent.endings.add('十三楼真相 · 无线电回声');
    recordWorldline(
      title: '线索交叉推理：解开十三楼真相',
      tag: '结局',
      summary: '频段录音 + 旧铜匙 + 值班页闭环',
    );
    pulseKinds({
      NodePrimitiveKind.subgraph,
      NodePrimitiveKind.mutate,
      NodePrimitiveKind.stage,
    });
    _log('真相解锁！无线电里的敲门声正是前任管理员留下的延时回声。', tone: 'ok');
    return true;
  }

  void avgReset() {
    _initAvg(recordRoot: false);
    _log('已重置值班室调查状态');
  }

  /* ========================================================================
     TRPG Dice + ActionDeck + Shop Runtime (Uses TextDiceEngine directly!)
     ======================================================================== */

  void _initTrpg({bool recordRoot = false}) {
    trpgSilver = (engine.initialResources['silver'] ?? 120).toInt();
    trpgStamina = (engine.initialResources['stamina'] ?? 10).toInt();
    trpgTrust = (engine.initialResources['trust'] ?? 55).toInt();
    trpgDc = (engine.initialResources['dc'] ?? 14).toInt();
    trpgStagedCardIds.clear();
    trpgLastRoll = null;
    trpgNarrative =
        '商队停泊在月潮浅湾的旧灯塔下，雾气中走来一名提着青铜灯的渡口税官。从下方交互盒选择最多 3 张手牌/技能提升胜率，再掷出 1d20 检定。';

    trpgCards
      ..clear()
      ..addAll([
        TrpgCard(
          id: 'card_bribe',
          tab: 'strategy',
          name: '潮汐通关贿礼',
          desc: '以 18 枚银币打点渡口文书，检定 +3',
          bonus: 3,
          silverCost: 18,
          icon: 'assets/works/relic_letter.png',
        ),
        TrpgCard(
          id: 'card_compass',
          tab: 'strategy',
          name: '旧星象罗盘',
          desc: '精准测算潮汐退落窗，检定 +2',
          bonus: 2,
          icon: 'assets/works/relic_compass.png',
        ),
        TrpgCard(
          id: 'card_bargain',
          tab: 'strategy',
          name: '双语契约谈判',
          desc: '消耗 2 体力核对旧账本，检定 +4',
          bonus: 4,
          staminaCost: 2,
          icon: 'assets/works/relic_key.png',
        ),
        TrpgCard(
          id: 'skill_lantern',
          tab: 'skill',
          name: '提灯辨伪',
          desc: '消耗 1 体力识破伪造税印，检定 +2',
          bonus: 2,
          staminaCost: 1,
          icon: 'assets/works/relic_lantern.png',
        ),
        TrpgCard(
          id: 'skill_ember',
          tab: 'skill',
          name: '余烬信号弹',
          desc: '消耗 3 体力召唤商队护卫威慑，检定 +5',
          bonus: 5,
          staminaCost: 3,
          icon: 'assets/works/relic_ember.png',
        ),
        TrpgCard(
          id: 'shop_crystal',
          tab: 'shop',
          name: '潮汐折射晶石',
          desc: '购买后永久加入手牌：每次检定额外 +3',
          bonus: 3,
          buyPrice: 45,
          owned: false,
          icon: 'assets/works/relic_crystal.png',
        ),
        TrpgCard(
          id: 'shop_seal',
          tab: 'shop',
          name: '港务局金印',
          desc: '购买后永久加入手牌：权威交涉检定 +4',
          bonus: 4,
          buyPrice: 68,
          owned: false,
          icon: 'assets/works/relic_key.png',
        ),
      ]);

    if (recordRoot && engine.worldlines.isEmpty) {
      recordWorldline(
        title: '月潮浅湾 · 渡口谈判',
        tag: '起点',
        summary: '银币 $trpgSilver · 体力 $trpgStamina · 声望 $trpgTrust · DC $trpgDc',
      );
    }
    _log('TRPG 跑团检定与商队交互盒已就绪 (1d20 vs DC $trpgDc)');
  }

  TrpgCard? trpgCardById(String id) =>
      trpgCards.where((c) => c.id == id).firstOrNull;

  bool trpgToggleStageCard(String cardId) {
    final card = trpgCardById(cardId);
    if (card == null || !card.owned) return false;
    if (trpgStagedCardIds.contains(cardId)) {
      trpgStagedCardIds.remove(cardId);
      return true;
    }
    if (trpgStagedCardIds.length >= 3) {
      _log('最多同时装配 3 张策略/技能卡', tone: 'warn');
      return false;
    }
    trpgStagedCardIds.add(cardId);
    pulseKinds({NodePrimitiveKind.ui, NodePrimitiveKind.rng});
    return true;
  }

  TextPendingRollCheck trpgBuildPendingCheck() {
    final mods = <TextDiceModifier>[];
    final trustMod = (trpgTrust - 50) ~/ 15;
    if (trustMod != 0) {
      mods.add(TextDiceModifier(label: '商队声望', value: trustMod));
    }
    for (final id in trpgStagedCardIds) {
      final c = trpgCardById(id);
      if (c != null) {
        mods.add(TextDiceModifier(label: c.name, value: c.bonus));
      }
    }
    return TextPendingRollCheck(
      id: 'trpg_dc_$trpgDc',
      label: '渡口交涉与通航检定',
      expr: '1d20',
      style: TextRollCheckStyle.horizon,
      compare: TextRollCompareMode.gte,
      dc: trpgDc,
      modifiers: mods,
      createdAt: DateTime(2026, 12, 19),
    );
  }

  double get trpgWinProbability =>
      TextDiceEngine.estimateWinProbability(trpgBuildPendingCheck());

  TextRollCheckResult? trpgRollCheck() {
    var totalSilverCost = 0;
    var totalStaminaCost = 0;
    for (final id in trpgStagedCardIds) {
      final c = trpgCardById(id);
      if (c != null) {
        totalSilverCost += c.silverCost;
        totalStaminaCost += c.staminaCost;
      }
    }
    if (trpgSilver < totalSilverCost) {
      _log('银币不足（需要 $totalSilverCost，当前 $trpgSilver）', tone: 'warn');
      return null;
    }
    if (trpgStamina < totalStaminaCost) {
      _log('体力不足（需要 $totalStaminaCost，当前 $trpgStamina）', tone: 'warn');
      return null;
    }

    trpgSilver -= totalSilverCost;
    trpgStamina -= totalStaminaCost;

    final pending = trpgBuildPendingCheck();
    final result = TextDiceEngine.evaluate(
      pending,
      random: _nextRandom(),
    );
    trpgLastRoll = result;
    trpgStagedCardIds.clear();

    switch (result.verdict) {
      case TextRollVerdict.critSuccess:
      case TextRollVerdict.extremeSuccess:
        trpgSilver += 42;
        trpgTrust = (trpgTrust + 14).clamp(0, 100);
        trpgNarrative =
            '【大成功 · ${result.total} vs DC $trpgDc】税官被你出示的星象潮汐表折服，不仅免除夜航关税，还额外赠予一份绝密盐路海图（银币 +42，声望 +14）。';
        engine.persistent.endings.add('黄金航路 · 渡口大捷');
      case TextRollVerdict.hardSuccess:
      case TextRollVerdict.success:
        trpgSilver += 24;
        trpgTrust = (trpgTrust + 8).clamp(0, 100);
        trpgNarrative =
            '【检定成功 · ${result.total} vs DC $trpgDc】提灯照亮契约印章，商队顺利通过浅湾闸口并卖出高价香料（银币 +24，声望 +8）。';
      case TextRollVerdict.partialSuccess:
        trpgSilver += 10;
        trpgNarrative =
            '【部分成功 · ${result.total} vs DC $trpgDc】商队勉强过关，但留下少量抵押货箱（银币 +10）。';
      case TextRollVerdict.failure:
        trpgTrust = (trpgTrust - 6).clamp(0, 100);
        trpgNarrative =
            '【检定失败 · ${result.total} vs DC $trpgDc】税官冷冷合上账簿，要求商队在雾气散去前原地待命（声望 -6）。';
      case TextRollVerdict.critFailure:
        trpgSilver = math.max(0, trpgSilver - 20);
        trpgTrust = (trpgTrust - 12).clamp(0, 100);
        trpgNarrative =
            '【大失败 · ${result.total} vs DC $trpgDc】海雾中骤起暗礁撞击，货舱受损并被追缴罚金（银币 -20，声望 -12）。';
      case TextRollVerdict.raw:
        trpgNarrative = '掷骰结果：${result.total}';
    }

    recordWorldline(
      title: '1d20 检定 ${result.total} (${result.verdict.isPass ? "通过" : "失手"})',
      tag: result.verdict.isCritical ? '暴击判定' : (result.verdict.isPass ? '通过' : '失手'),
      summary: '银币 $trpgSilver · 体力 $trpgStamina · 声望 $trpgTrust',
    );
    pulseKinds({
      NodePrimitiveKind.rng,
      NodePrimitiveKind.aigm,
      NodePrimitiveKind.mutate,
      NodePrimitiveKind.ui,
    });
    _log(result.toModelSummary(), tone: result.verdict.isPass ? 'ok' : 'warn');
    return result;
  }

  bool trpgBuyItem(String cardId) {
    final card = trpgCardById(cardId);
    if (card == null || card.owned) return false;
    if (trpgSilver < card.buyPrice) {
      _log('银币不足，无法购买「${card.name}」（需 ${card.buyPrice}）', tone: 'warn');
      return false;
    }
    trpgSilver -= card.buyPrice;
    card.owned = true;
    pulseKinds({NodePrimitiveKind.subgraph, NodePrimitiveKind.mutate});
    _log('商店交易子图结算：购入「${card.name}」(-${card.buyPrice} 银币)，已可在检定中装配！', tone: 'ok');
    return true;
  }

  void trpgAiGmEvent() {
    final roll = _nextRandom().nextInt(3);
    if (roll == 0) {
      trpgDc = 12;
      trpgStamina = math.min(12, trpgStamina + 2);
      trpgNarrative = '【AI-GM 潮汐顺风】海雾意外散开，灯塔值守放低闸门，下次通航检定难度降至 DC 12（体力 +2）。';
    } else if (roll == 1) {
      trpgDc = 16;
      trpgSilver += 15;
      trpgNarrative = '【AI-GM 走私商船靠近】神秘货船愿以 15 银币换取庇护，但港务巡查更严，检定升至 DC 16。';
    } else {
      trpgDc = 14;
      trpgNarrative = '【AI-GM 钟声三响】潮汐开始回落，税官催促你尽快出示凭证（当前 DC 14）。';
    }
    pulseKinds({NodePrimitiveKind.aigm, NodePrimitiveKind.stage});
    _log('AI-GM 导演节点触发新事件 -> 当前 DC $trpgDc', tone: 'accent');
  }

  void trpgReset() {
    _initTrpg(recordRoot: false);
    _log('已重置月潮商路 TRPG 运行态');
  }

  /* ========================================================================
     Branching Worldlines (Snapshot + Jump-and-Branch)
     ======================================================================== */

  Map<String, dynamic> _captureSnapshot() => switch (engine.genre) {
    GameGenrePreset.gal || GameGenrePreset.custom => {
      'galLineId': galLineId,
      'galResources': Map<String, num>.from(galResources),
      'galFlags': Map<String, bool>.from(galFlags),
      'galQteResult': galQteResult,
    },
    GameGenrePreset.slg => {
      'slgTurn': slgTurn,
      'slgGold': slgGold,
      'slgFood': slgFood,
      'slgMorale': slgMorale,
      'slgBlizzardOn': slgBlizzardOn,
      'slgOutcome': slgOutcome,
      'slgUnits': [for (final u in slgUnits) u.toJson()],
    },
    GameGenrePreset.avg => {
      'avgRadioMhz': avgRadioMhz,
      'avgLocked': avgLocked,
      'avgDrawerSearched': avgDrawerSearched,
      'avgTruthUnlocked': avgTruthUnlocked,
      'avgSanity': avgSanity,
      'avgClues': avgClues.toList(),
    },
    GameGenrePreset.trpg => {
      'trpgSilver': trpgSilver,
      'trpgStamina': trpgStamina,
      'trpgTrust': trpgTrust,
      'trpgDc': trpgDc,
      'trpgNarrative': trpgNarrative,
      'ownedCards': [for (final c in trpgCards) if (c.owned) c.id],
    },
  };

  void _restoreSnapshot(Map<String, dynamic> snap) {
    switch (engine.genre) {
      case GameGenrePreset.gal:
      case GameGenrePreset.custom:
        galLineId = snap['galLineId'] as String? ?? galLineId;
        galResources
          ..clear()
          ..addAll({
            for (final e in (snap['galResources'] as Map? ?? const {}).entries)
              e.key.toString(): (e.value as num? ?? 0),
          });
        galFlags
          ..clear()
          ..addAll({
            for (final e in (snap['galFlags'] as Map? ?? const {}).entries)
              e.key.toString(): e.value == true,
          });
        galQteResult = snap['galQteResult'] as String?;
        galQteActive = false;
        engine.activeLineId = galLineId;
      case GameGenrePreset.slg:
        slgTurn = (snap['slgTurn'] as num? ?? 1).toInt();
        slgGold = (snap['slgGold'] as num? ?? 120).toInt();
        slgFood = (snap['slgFood'] as num? ?? 64).toInt();
        slgMorale = (snap['slgMorale'] as num? ?? 84).toInt();
        slgBlizzardOn = snap['slgBlizzardOn'] == true;
        slgOutcome = snap['slgOutcome'] as String?;
        slgSelectedUnitId = null;
        for (final raw in (snap['slgUnits'] as List? ?? const [])) {
          if (raw is! Map) continue;
          final u = slgUnits.where((x) => x.id == raw['id']).firstOrNull;
          if (u != null) {
            u.r = (raw['r'] as num? ?? u.r).toInt();
            u.c = (raw['c'] as num? ?? u.c).toInt();
            u.hp = (raw['hp'] as num? ?? u.hp).toInt();
            u.atk = (raw['atk'] as num? ?? u.atk).toInt();
            u.acted = raw['acted'] == true;
          }
        }
      case GameGenrePreset.avg:
        avgRadioMhz = (snap['avgRadioMhz'] as num? ?? 91.2).toDouble();
        avgLocked = snap['avgLocked'] == true;
        avgDrawerSearched = snap['avgDrawerSearched'] == true;
        avgTruthUnlocked = snap['avgTruthUnlocked'] == true;
        avgSanity = (snap['avgSanity'] as num? ?? 82).toInt();
        avgClues
          ..clear()
          ..addAll(List<String>.from(snap['avgClues'] as List? ?? const []));
      case GameGenrePreset.trpg:
        trpgSilver = (snap['trpgSilver'] as num? ?? 120).toInt();
        trpgStamina = (snap['trpgStamina'] as num? ?? 10).toInt();
        trpgTrust = (snap['trpgTrust'] as num? ?? 55).toInt();
        trpgDc = (snap['trpgDc'] as num? ?? 14).toInt();
        trpgNarrative = snap['trpgNarrative'] as String? ?? trpgNarrative;
        trpgStagedCardIds.clear();
        final owned = Set<String>.from(snap['ownedCards'] as List? ?? const []);
        for (final c in trpgCards) {
          c.owned = owned.contains(c.id);
        }
    }
  }

  GameWorldlineNode recordWorldline({
    required String title,
    String tag = '分叉',
    String summary = '',
  }) {
    final parentId = engine.currentWorldlineId.isEmpty
        ? null
        : engine.currentWorldlineId;
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final node = GameWorldlineNode(
      id: 'wl_${const Uuid().v4().substring(0, 8)}',
      parentId: parentId,
      title: title,
      tag: tag,
      summary: summary,
      timestamp: ts,
      snapshot: jsonDecode(jsonEncode(_captureSnapshot())) as Map<String, dynamic>,
    );
    engine.worldlines.add(node);
    engine.currentWorldlineId = node.id;
    return node;
  }

  bool jumpWorldline(String worldlineId) {
    final target = engine.worldlines
        .where((w) => w.id == worldlineId)
        .firstOrNull;
    if (target == null) return false;
    _restoreSnapshot(target.snapshot);
    engine.currentWorldlineId = target.id;
    _log('已回溯至世界线节点「${target.title}」，后续选择将从此处开出新分支。', tone: 'accent');
    pulseKinds({NodePrimitiveKind.state, NodePrimitiveKind.stage});
    return true;
  }

  void toggleWorldlineStar(String worldlineId) {
    final node = engine.worldlines
        .where((w) => w.id == worldlineId)
        .firstOrNull;
    if (node != null) node.starred = !node.starred;
  }

  void setWorldlineNote(String worldlineId, String note) {
    final node = engine.worldlines
        .where((w) => w.id == worldlineId)
        .firstOrNull;
    if (node != null) node.note = note;
  }

  Map<String, dynamic> liveStateSummary() => {
    'genre': engine.genre.id,
    'seed': engine.runtimeSeed,
    'currentWorldlineId': engine.currentWorldlineId,
    'runtime': _captureSnapshot(),
    'persistent': engine.persistent.toJson(),
  };
}

/* ==========================================================================
   4 Flagship `wof-game/2` Samples + Blank Builder + `wof-game/1` Upgrader
   ========================================================================== */

class GameNodeSamples {
  GameNodeSamples._();

  static GameProject sakuraPlatform({String? id}) {
    final subgraphs = GameSubgraphTemplate.builtinLibrary();
    final galStepper = subgraphs.firstWhere((s) => s.id == 'sg_gal_stepper');
    final qteLocal = subgraphs.firstWhere((s) => s.id == 'sg_qte_local');

    final engine = GameNodeEngine(
      genre: GameGenrePreset.gal,
      activeLineId: 'L01',
      initialResources: {'affinity': 56, 'resolve': 42, 'sakura': 2},
      rpMountedSubgraphs: ['sg_gal_stepper'],
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(
            id: 'n_in',
            kind: NodePrimitiveKind.input,
            title: '点击 / 选项 / 快捷键入口',
            x: 40,
            y: 120,
            summary: 'click / Auto / Skip / Q.Save',
          ),
          GameGraphNode(
            id: 'n_sg_gal',
            kind: NodePrimitiveKind.subgraph,
            title: '子图：Galgame 剧本步进器',
            x: 310,
            y: 50,
            summary: '4 节点封装 · 双击钻入内部',
            subgraphRef: galStepper.id,
            internal: galStepper.graph.deepCopy(),
          ),
          GameGraphNode(
            id: 'n_sg_qte',
            kind: NodePrimitiveKind.subgraph,
            title: '子图：60fps 局部实时 QTE',
            x: 310,
            y: 235,
            summary: '局部 60fps 光标 -> 单次事务回写',
            subgraphRef: qteLocal.id,
            internal: qteLocal.graph.deepCopy(),
          ),
          GameGraphNode(
            id: 'n_js_bonus',
            kind: NodePrimitiveKind.script,
            title: 'JS：樱雨好感增幅钩子',
            x: 610,
            y: 50,
            summary: 'gal_sakura_bonus (+2)',
            hook: 'gal_sakura_bonus',
            code:
                'function run(ctx) {\n  // 在樱雨场景触发好感加分时额外追加 +2\n  return { affinityBonus: 2 };\n}',
          ),
          GameGraphNode(
            id: 'n_branch',
            kind: NodePrimitiveKind.branch,
            title: '真结局门槛分支',
            x: 610,
            y: 235,
            summary: 'affinity >= 70 && qte_win',
          ),
          GameGraphNode(
            id: 'n_state',
            kind: NodePrimitiveKind.state,
            title: '权威状态 + 跨周目持久层',
            x: 900,
            y: 60,
            summary: 'affinity / seenLines / CG',
          ),
          GameGraphNode(
            id: 'n_stage',
            kind: NodePrimitiveKind.stage,
            title: '5 层舞台与 4 轨声场',
            x: 900,
            y: 235,
            summary: '6+1 槽位 · 樱雨粒子 · 4-bus',
          ),
        ],
        edges: const [
          GameGraphEdge(id: 'e1', fromNode: 'n_in', fromPort: 'exec', toNode: 'n_sg_gal', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'e2', fromNode: 'n_in', fromPort: 'exec', toNode: 'n_sg_qte', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'e3', fromNode: 'n_sg_gal', fromPort: 'done', toNode: 'n_js_bonus', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'e4', fromNode: 'n_sg_qte', fromPort: 'done', toNode: 'n_branch', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'e5', fromNode: 'n_js_bonus', fromPort: 'patch', toNode: 'n_state', toPort: 'write', dtype: NodePortType.state),
          GameGraphEdge(id: 'e6', fromNode: 'n_branch', fromPort: 'true', toNode: 'n_stage', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'e7', fromNode: 'n_state', fromPort: 'read', toNode: 'n_stage', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
      assets: GamePresetAssets(
        chars: [
          GameCharacterAsset(
            id: 'char:xiu',
            charId: 'xiu',
            name: '阿绣',
            role: '末班电车同路人',
            defaultSlot: 'rb',
            artwork: 'assets/works/xiu.png',
            bio: '总在春雨落下时守在临海站台，伞骨里藏着一张泛黄的旧车票。',
            layeredHeadBody: true,
            expressions: const ['微笑', '犹豫', '惊讶', '释然'],
          ),
          GameCharacterAsset(
            id: 'char:lin',
            charId: 'lin',
            name: '林夜',
            role: '值班站务员',
            defaultSlot: 'lb',
            artwork: 'assets/works/lin.png',
            bio: '习惯把站台钟表调快一分钟的少年，记着所有未曾寄出的车票编号。',
            expressions: const ['平静', '警觉', '微笑'],
          ),
          GameCharacterAsset(
            id: 'char:yan',
            charId: 'yan',
            name: '陈砚',
            role: '旧铁道技师',
            defaultSlot: 'lm',
            artwork: 'assets/works/yan.png',
            bio: '负责检修临海线的老信号灯，知道三年前末班车停运的真正缘由。',
            expressions: const ['沉思', '微笑'],
          ),
        ],
        scenes: [
          GameSceneAsset(
            id: 'bg:sea',
            name: '临海樱落站台',
            artwork: 'assets/works/sea.png',
            ambient: 'rain',
            transition: 'fade',
            shader: 'searail',
            note: '春雨与远方灯塔倒影，适合序章与重逢场景。',
          ),
          GameSceneAsset(
            id: 'bg:light',
            name: '灯火候车廊',
            artwork: 'assets/works/light.png',
            ambient: 'embers',
            transition: 'blur',
            shader: 'lanterndrift',
            note: '暖色玻璃窗与湿润木椅，适合双人长对话。',
          ),
          GameSceneAsset(
            id: 'bg:hall',
            name: '旧站务长廊',
            artwork: 'assets/works/hall.png',
            ambient: 'none',
            transition: 'black',
            shader: 'none',
            note: '昏暗走廊，陈列着往年的列车时刻牌。',
          ),
        ],
        scriptLines: [
          GameScriptLine(
            id: 'L01',
            title: '01 · 末班前的春雨',
            bg: 'assets/works/sea.png',
            ambient: 'rain',
            shader: 'searail',
            speaker: '阿绣',
            text: '「23 点 47 分。广播说海风太大，最后一班临海电车还要晚点五分钟……你也在等这趟车吗？」',
            sprites: [
              GameStageSprite(slot: 'rb', charId: 'xiu', speaking: true, kinematic: 'breathe'),
            ],
            nextLineId: 'L02',
          ),
          GameScriptLine(
            id: 'L02',
            title: '02 · 伞下的站台对谈',
            bg: 'assets/works/sea.png',
            ambient: 'rain',
            shader: 'searail',
            speaker: '林夜',
            text: '「站台的风把雨丝吹斜了。如果愿意的话，可以站到屋檐里面来，顺便帮我看看这块停走的表。」',
            sprites: [
              GameStageSprite(slot: 'lb', charId: 'lin', speaking: true, kinematic: 'enter_left'),
              GameStageSprite(slot: 'rb', charId: 'xiu', speaking: false),
            ],
            choices: [
              GameScriptChoice(
                label: '把热茶递给阿绣，聊起三年前的约定',
                nextLineId: 'L03',
                tag: '温柔',
                wlTitle: '递出热茶与旧约定',
                delta: {'affinity': 12, 'resolve': 6},
              ),
              GameScriptChoice(
                label: '先向陈砚打听信号灯故障的真相',
                nextLineId: 'L04',
                tag: '探查',
                wlTitle: '转向信号灯真相',
                delta: {'resolve': 12, 'affinity': 4},
              ),
            ],
          ),
          GameScriptLine(
            id: 'L03',
            title: '03 · 候车廊的暖灯',
            bg: 'assets/works/light.png',
            bgTransition: 'blur',
            ambient: 'embers',
            shader: 'lanterndrift',
            speaker: '阿绣',
            text: '「你还记得啊……那张写着返程日期的旧票根，我一直夹在伞骨里。可是刚才一阵海风，它好像松开了！」',
            sprites: [
              GameStageSprite(slot: 'rb', charId: 'xiu', speaking: true, fx: 'blush', kinematic: 'hop'),
            ],
            triggerQte: true,
            nextLineId: 'L05',
          ),
          GameScriptLine(
            id: 'L04',
            title: '04 · 站务长廊与旧钟',
            bg: 'assets/works/hall.png',
            bgTransition: 'black',
            speaker: '陈砚',
            text: '「别怪信号灯晚亮，年轻人。三年前那趟车其实没错过站，只是车上的人都在等彼此先迈出一步。」',
            sprites: [
              GameStageSprite(slot: 'lm', charId: 'yan', speaking: true),
              GameStageSprite(slot: 'rb', charId: 'xiu', speaking: false),
            ],
            nextLineId: 'L05',
          ),
          GameScriptLine(
            id: 'L05',
            title: '05 · 车灯穿透雨幕',
            bg: 'assets/works/sea.png',
            ambient: 'rain',
            shader: 'searail',
            speaker: '阿绣',
            text: '「远处亮起车灯了。车门只停三十秒——这一次，你要跟我一起上车，还是继续留在这座站台？」',
            sprites: [
              GameStageSprite(slot: 'lb', charId: 'lin', speaking: false),
              GameStageSprite(slot: 'rb', charId: 'xiu', speaking: true, material: 'rim_gold'),
            ],
            choices: [
              GameScriptChoice(
                label: '牵起她的手登上末班电车（真结局）',
                nextLineId: 'L06_TRUE',
                tag: '真结局',
                wlTitle: '牵手共乘末班电车',
                reqStat: 'affinity',
                reqMin: 70,
                reqText: '需要阿绣好感 >= 70（可通过递热茶 + QTE 命中达成）',
                delta: {'affinity': 15},
              ),
              GameScriptChoice(
                label: '交换旧车票，约定明年花季再见',
                nextLineId: 'L07_PROMISE',
                tag: '约定',
                wlTitle: '交换旧票根的约定',
                delta: {'resolve': 8},
              ),
              GameScriptChoice(
                label: '目送电车驶入雨夜',
                nextLineId: 'L08_MISS',
                tag: '余韵',
                wlTitle: '目送末班电车远去',
              ),
            ],
          ),
          GameScriptLine(
            id: 'L06_TRUE',
            title: '结局 A · 樱落同行',
            bg: 'assets/works/light.png',
            ambient: 'embers',
            shader: 'lanterndrift',
            speaker: '阿绣',
            text: '「车门关上了。窗外的海风还在吹，但车厢里的暖光，终于照到我们两个人的座位上了。」',
            sprites: [
              GameStageSprite(slot: 'center', charId: 'xiu', speaking: true, material: 'rim_gold', fx: 'sparkle'),
            ],
            cgUnlock: 'cg_sakura_true',
            endingTitle: '真结局 · 樱落同行',
          ),
          GameScriptLine(
            id: 'L07_PROMISE',
            title: '结局 B · 明年春信',
            bg: 'assets/works/sea.png',
            ambient: 'rain',
            speaker: '阿绣',
            text: '「那说好了，这半张车票归你保管。明年春天第一场雨落下时，我还会在这班车上向你招手。」',
            sprites: [
              GameStageSprite(slot: 'rb', charId: 'xiu', speaking: true),
            ],
            cgUnlock: 'cg_sakura_promise',
            endingTitle: '约定结局 · 明年春信',
          ),
          GameScriptLine(
            id: 'L08_MISS',
            title: '结局 C · 雨夜余灯',
            bg: 'assets/works/hall.png',
            speaker: '林夜',
            text: '「尾灯消失在海堤尽头。墙上的钟重新走动，只剩站台广播轻声念着下一趟黎明班次。」',
            sprites: [
              GameStageSprite(slot: 'lb', charId: 'lin', speaking: true),
            ],
            endingTitle: '余韵结局 · 雨夜余灯',
          ),
        ],
        tables: [
          GameDataTable(
            id: 'table:items',
            name: '剧情道具与信物',
            description: '可在对话选项与条件分支节点中引用的关键物品表',
            columns: const ['ID', '道具名', '好感权重', '效果说明'],
            rows: [
              GameDataRow(id: 'item_ticket', name: '三年前的旧票根', icon: 'assets/works/relic_letter.png', numValue: 12, numField: 'affinity', effect: '保留真结局对话入口'),
              GameDataRow(id: 'item_tea', name: '贩卖机热焙茶', icon: 'assets/works/relic_lantern.png', numValue: 10, numField: 'affinity', effect: '站台候车时赠送触发好感加成'),
              GameDataRow(id: 'item_watch', name: '慢一拍的怀表', icon: 'assets/works/relic_compass.png', numValue: 8, numField: 'resolve', effect: '校准陈砚的信号灯线索'),
            ],
          ),
        ],
        audioTracks: [
          GameAudioAsset(id: 'bgm:station', bus: 'music', name: '临海站台 · 钢琴独奏', file: 'station_piano.ogg', duration: '02:48', loop: true, volume: 72),
          GameAudioAsset(id: 'amb:spring_rain', bus: 'ambient', name: '春雨敲檐与海浪底噪', file: 'spring_rain.ogg', duration: '04:10', loop: true, volume: 56),
          GameAudioAsset(id: 'sfx:train_bell', bus: 'sfx', name: '站台发车铃声', file: 'train_bell.wav', duration: '00:03', loop: false, volume: 86),
          GameAudioAsset(id: 'vox:xiu_01', bus: 'voice', name: '阿绣 · 序章台词语音', file: 'xiu_01.wav', duration: '00:07', loop: false, volume: 92),
        ],
        cgGallery: [
          GameCgEntry(id: 'cg_sakura_true', title: '末班车厢的暖光', artwork: 'assets/works/light.png', tag: '真结局 CG'),
          GameCgEntry(id: 'cg_sakura_promise', title: '雨幕中的旧票根', artwork: 'assets/works/sea.png', tag: '约定 CG'),
          GameCgEntry(id: 'cg_sakura_station', title: '23:47 临海站台', artwork: 'assets/works/print4.jpg', tag: '序章氛围'),
        ],
      ),
      stageLab: GameStageLabState(
        bg: 'assets/works/sea.png',
        ambient: 'rain',
        shader: 'searail',
        activeSlot: 'rb',
        slots: {
          'lb': GameStageSprite(slot: 'lb', charId: 'lin', speaking: false),
          'rb': GameStageSprite(slot: 'rb', charId: 'xiu', speaking: true, kinematic: 'breathe'),
        },
      ),
    );

    final world = GameWorld(categories: ['角色', '地点', '信物', '世界观']);
    world.put(const TextLorebookEntry(id: 'lore_station', name: '临海樱落站', category: '地点', content: '旧铁道终点站，每逢春雨季 23:47 会有末班海景电车靠站。', keys: ['站台', '电车', '临海'], triggerMode: LorebookTriggerMode.keyword));
    world.put(const TextLorebookEntry(id: 'lore_ticket', name: '返程旧票根', category: '信物', content: '三年前阿绣与主角约定重逢时撕下的一半车票。', keys: ['票根', '车票', '约定'], triggerMode: LorebookTriggerMode.keyword));
    world.put(const TextLorebookEntry(id: 'lore_tone', name: '叙事基调', category: '世界观', content: '温柔、克制的日式海滨视觉小说氛围，强调细雨与灯火对比。', keys: [], triggerMode: LorebookTriggerMode.constant));

    return GameProject(
      id: id ?? 'sample_node_gal_sakura',
      title: '樱落站台 · 末班电车',
      description: '日式 Galgame 完整示范：5 层舞台、6+1 立绘槽位、局部 60fps QTE、跨周目 CG 与分支世界线。',
      world: world,
      nodeEngine: engine,
    );
  }

  static GameProject frostportTactics({String? id}) {
    final subgraphs = GameSubgraphTemplate.builtinLibrary();
    final slgEco = subgraphs.firstWhere((s) => s.id == 'sg_slg_economy');

    final engine = GameNodeEngine(
      genre: GameGenrePreset.slg,
      initialResources: {'gold': 120, 'food': 64, 'morale': 84},
      rpMountedSubgraphs: ['sg_slg_economy'],
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 's_in', kind: NodePrimitiveKind.input, title: '棋盘格点击 / 选兵', x: 40, y: 110, summary: 'onTileClick(r, c)'),
          GameGraphNode(id: 's_clk', kind: NodePrimitiveKind.clock, title: '回合时钟与敌军 AI', x: 40, y: 260, summary: 'turnEnd -> enemyAI'),
          GameGraphNode(id: 's_sg', kind: NodePrimitiveKind.subgraph, title: '子图：SLG 据点产收结算', x: 330, y: 240, summary: '4 节点封装 · 双击钻入', subgraphRef: slgEco.id, internal: slgEco.graph.deepCopy()),
          GameGraphNode(
            id: 's_js',
            kind: NodePrimitiveKind.script,
            title: 'JS：偶数回合暴雪减速',
            x: 330,
            y: 70,
            summary: 'slg_blizzard (move -1)',
            hook: 'slg_blizzard',
            code:
                'function run(ctx) {\n  // 偶数回合触发暴雪，我方与敌方移动力 -1\n  return { blizzard: ctx.turn % 2 === 0 };\n}',
          ),
          GameGraphNode(id: 's_mut', kind: NodePrimitiveKind.mutate, title: '战损与据点状态事务', x: 630, y: 150, summary: 'applyDamage + captureFort'),
          GameGraphNode(id: 's_grid', kind: NodePrimitiveKind.canvas, title: '7x5 战术地形棋盘', x: 910, y: 150, summary: 'Flutter Grid + 移动/射程高亮'),
        ],
        edges: const [
          GameGraphEdge(id: 'se1', fromNode: 's_in', fromPort: 'exec', toNode: 's_mut', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'se2', fromNode: 's_clk', fromPort: 'tick', toNode: 's_sg', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'se3', fromNode: 's_clk', fromPort: 'tick', toNode: 's_js', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'se4', fromNode: 's_sg', fromPort: 'patch', toNode: 's_mut', toPort: 'state', dtype: NodePortType.state),
          GameGraphEdge(id: 'se5', fromNode: 's_js', fromPort: 'patch', toNode: 's_mut', toPort: 'state', dtype: NodePortType.state),
          GameGraphEdge(id: 'se6', fromNode: 's_mut', fromPort: 'patch', toNode: 's_grid', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
      assets: GamePresetAssets(
        chars: [
          GameCharacterAsset(id: 'char:lin_shield', charId: 'lin', name: '霜港重盾', role: '前排守备', defaultSlot: 'lb', artwork: 'assets/works/lin.png', bio: '高防低移重步兵，擅长坚守据点。'),
          GameCharacterAsset(id: 'char:xiu_rider', charId: 'xiu', name: '雪鸮游骑', role: '侧翼突击', defaultSlot: 'rb', artwork: 'assets/works/xiu.png', bio: '3 格高机动力，擅长绕后奇袭。'),
          GameCharacterAsset(id: 'char:yan_bow', charId: 'yan', name: '灯塔长弓', role: '2 格远程', defaultSlot: 'lm', artwork: 'assets/works/yan.png', bio: '远程压制单位，无需贴身即可输出。'),
        ],
        scenes: [
          GameSceneAsset(id: 'bg:frostport', name: '霜港北岸防线', artwork: 'assets/works/tower.png', ambient: 'snow', shader: 'nuclear_winter', note: '7x5 战术棋盘背景氛围'),
        ],
        tables: [
          GameDataTable(
            id: 'table:units',
            name: 'SLG 兵种攻击力表（实时同步棋盘）',
            description: '直接修改此处 ATK 数值，返回创作台即可在 7x5 战术棋盘生效',
            columns: const ['ID', '兵种', 'ATK', '战术定位'],
            rows: [
              GameDataRow(id: 'u_lin', refId: 'u_lin', name: '霜港重盾', numValue: 11, numField: 'atk', effect: 'HP 32 / DEF 5 / MOV 2 / 射程 1'),
              GameDataRow(id: 'u_xiu', refId: 'u_xiu', name: '雪鸮游骑', numValue: 13, numField: 'atk', effect: 'HP 24 / DEF 3 / MOV 3 / 射程 1'),
              GameDataRow(id: 'u_yan', refId: 'u_yan', name: '灯塔长弓', numValue: 12, numField: 'atk', effect: 'HP 20 / DEF 2 / MOV 2 / 射程 2'),
            ],
          ),
        ],
        audioTracks: [
          GameAudioAsset(id: 'bgm:frost_march', bus: 'music', name: '霜港冬日行军', file: 'frost_march.ogg', duration: '03:12', loop: true, volume: 74),
          GameAudioAsset(id: 'amb:blizzard', bus: 'ambient', name: '北境寒风呼啸', file: 'blizzard.ogg', duration: '03:40', loop: true, volume: 60),
        ],
      ),
      stageLab: GameStageLabState(bg: 'assets/works/tower.png', ambient: 'snow', shader: 'nuclear_winter'),
    );

    final world = GameWorld(categories: ['阵营', '地形', '战法']);
    world.put(const TextLorebookEntry(id: 'slg_fort', name: '冰原据点', category: '地形', content: '驻守据点可提供 +3 防御加成，并在回合结束产出军费与粮草。', keys: ['据点', '军费', '粮草'], triggerMode: LorebookTriggerMode.keyword));
    world.put(const TextLorebookEntry(id: 'slg_blizz', name: '寒潮暴雪', category: '战法', content: '偶数回合由自定义 JS 节点触发，全场移动力下降 1 格。', keys: ['暴雪', '移动力'], triggerMode: LorebookTriggerMode.keyword));

    return GameProject(
      id: id ?? 'sample_node_slg_frostport',
      title: '霜港防线 · 战术演推',
      description: 'SLG 策略战棋示范：7x5 原生地形棋盘、据点产收子图、自定义 JS 暴雪钩子与实时数据表联动。',
      world: world,
      nodeEngine: engine,
    );
  }

  static GameProject floor13Logbook({String? id}) {
    final subgraphs = GameSubgraphTemplate.builtinLibrary();
    final clueSub = subgraphs.firstWhere((s) => s.id == 'sg_clue_deduct');

    final engine = GameNodeEngine(
      genre: GameGenrePreset.avg,
      initialResources: {'sanity': 82},
      customState: {'avgTargetMhz': 96.4},
      rpMountedSubgraphs: ['sg_clue_deduct'],
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'a_ui', kind: NodePrimitiveKind.ui, title: '收音调频旋钮 (MHz)', x: 40, y: 110, summary: '88.0..108.0 -> 96.4'),
          GameGraphNode(id: 'a_in', kind: NodePrimitiveKind.input, title: '搜查抽屉与证物点击', x: 40, y: 260, summary: 'inspect(drawer)'),
          GameGraphNode(id: 'a_sg', kind: NodePrimitiveKind.subgraph, title: '子图：线索交叉推理引擎', x: 360, y: 175, summary: '3 节点封装 · 双击钻入', subgraphRef: clueSub.id, internal: clueSub.graph.deepCopy()),
          GameGraphNode(id: 'a_stage', kind: NodePrimitiveKind.stage, title: '值班室舞台与电台滤波', x: 690, y: 175, summary: 'radio filter + silhouette'),
        ],
        edges: const [
          GameGraphEdge(id: 'ae1', fromNode: 'a_ui', fromPort: 'action', toNode: 'a_sg', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ae2', fromNode: 'a_in', fromPort: 'exec', toNode: 'a_sg', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ae3', fromNode: 'a_sg', fromPort: 'done', toNode: 'a_stage', toPort: 'exec', dtype: NodePortType.exec),
        ],
      ),
      assets: GamePresetAssets(
        chars: [
          GameCharacterAsset(id: 'char:lin_guard', charId: 'lin', name: '林夜', role: '夜班管理员', defaultSlot: 'lb', artwork: 'assets/works/lin.png', bio: '接手十三楼夜班的管理员。'),
        ],
        scenes: [
          GameSceneAsset(id: 'bg:hall13', name: '十三楼走廊', artwork: 'assets/works/hall.png', ambient: 'none', note: '值班室门外走廊'),
          GameSceneAsset(id: 'bg:lift13', name: '96 号老式电梯', artwork: 'assets/works/lift.png', ambient: 'none', note: '午夜停运却偶发亮灯'),
        ],
        tables: [
          GameDataTable(
            id: 'table:clues',
            name: '十三楼证物与线索表',
            columns: const ['ID', '线索名', '关联度', '推理备注'],
            rows: [
              GameDataRow(id: 'clue_rulebook', name: '值班室守则', icon: 'assets/works/relic_letter.png', numValue: 1, effect: '开局持有，标注异常频段范围'),
              GameDataRow(id: 'clue_freq', name: '96.4 MHz 录音', icon: 'assets/works/radio.png', numValue: 2, effect: '调频锁定后取得'),
              GameDataRow(id: 'clue_key', name: '旧铜匙与值班页', icon: 'assets/works/relic_key.png', numValue: 2, effect: '搜查暗格抽屉取得'),
            ],
          ),
        ],
        audioTracks: [
          GameAudioAsset(id: 'amb:radio_static', bus: 'ambient', name: '对讲机电台白噪', file: 'radio_static.ogg', duration: '02:30', loop: true, volume: 64),
        ],
        cgGallery: [
          GameCgEntry(id: 'cg_avg_truth', title: '无线电回声真相', artwork: 'assets/works/lift.png', tag: '真相 CG'),
        ],
      ),
      stageLab: GameStageLabState(bg: 'assets/works/hall.png', audioFilter: 'radio'),
    );

    final world = GameWorld(categories: ['规则', '地点', '物件']);
    world.put(const TextLorebookEntry(id: 'avg_rule', name: '夜班守则 #7', category: '规则', content: '听见敲门声前必须将对讲机调准至 96.4 MHz 核对暗号。', keys: ['对讲机', '96.4', '暗号'], triggerMode: LorebookTriggerMode.keyword));

    return GameProject(
      id: id ?? 'sample_node_avg_floor13',
      title: '十三楼值班簿 · 异常频道',
      description: '悬疑 AVG 解谜示范：实时收音调频旋钮、证物暗格搜查、交叉推理子图与电台声场滤波。',
      world: world,
      nodeEngine: engine,
    );
  }

  static GameProject moontideCaravan({String? id}) {
    final subgraphs = GameSubgraphTemplate.builtinLibrary();
    final shopSub = subgraphs.firstWhere((s) => s.id == 'sg_shop_inv');

    final engine = GameNodeEngine(
      genre: GameGenrePreset.trpg,
      initialResources: {'silver': 120, 'stamina': 10, 'trust': 55, 'dc': 14},
      rpMountedSubgraphs: ['sg_shop_inv'],
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 't_ui', kind: NodePrimitiveKind.ui, title: '玩家交互盒（手牌/技能/商店）', x: 40, y: 110, summary: 'stage up to 3 cards'),
          GameGraphNode(id: 't_sg', kind: NodePrimitiveKind.subgraph, title: '子图：商店交易与背包', x: 340, y: 255, summary: '4 节点封装 · 双击钻入', subgraphRef: shopSub.id, internal: shopSub.graph.deepCopy()),
          GameGraphNode(id: 't_rng', kind: NodePrimitiveKind.rng, title: '1d20 命运检定引擎', x: 340, y: 70, summary: 'TextDiceEngine · 可重放种子'),
          GameGraphNode(id: 't_aigm', kind: NodePrimitiveKind.aigm, title: 'AI-GM 商路裁决导演', x: 640, y: 70, summary: '依据骰果生成商路叙事'),
          GameGraphNode(id: 't_mut', kind: NodePrimitiveKind.mutate, title: '银币 / 体力 / 声望回写', x: 640, y: 255, summary: 'patch(silver, trust)'),
          GameGraphNode(id: 't_stage', kind: NodePrimitiveKind.stage, title: '月潮浅湾舞台呈现', x: 920, y: 155, summary: '海雾灯塔 + 骰果条'),
        ],
        edges: const [
          GameGraphEdge(id: 'te1', fromNode: 't_ui', fromPort: 'action', toNode: 't_rng', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'te2', fromNode: 't_ui', fromPort: 'action', toNode: 't_sg', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'te3', fromNode: 't_rng', fromPort: 'pass', toNode: 't_aigm', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'te4', fromNode: 't_aigm', fromPort: 'patch', toNode: 't_mut', toPort: 'state', dtype: NodePortType.state),
          GameGraphEdge(id: 'te5', fromNode: 't_sg', fromPort: 'patch', toNode: 't_mut', toPort: 'state', dtype: NodePortType.state),
          GameGraphEdge(id: 'te6', fromNode: 't_mut', fromPort: 'patch', toNode: 't_stage', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
      assets: GamePresetAssets(
        chars: [
          GameCharacterAsset(id: 'char:yan_guide', charId: 'yan', name: '陈砚 · 领航员', role: '商队向导', defaultSlot: 'rb', artwork: 'assets/works/yan.png', bio: '熟知月潮浅湾每一座灯塔暗语的领航员。'),
        ],
        scenes: [
          GameSceneAsset(id: 'bg:moontide', name: '月潮浅湾旧灯塔', artwork: 'assets/works/sea.png', ambient: 'embers', shader: 'tidal_atrium', note: 'TRPG 商路主场景'),
        ],
        tables: [
          GameDataTable(
            id: 'table:relics',
            name: '商队遗物与加成表',
            columns: const ['ID', '遗物', '加值', '效果'],
            rows: [
              GameDataRow(id: 'card_compass', name: '旧星象罗盘', icon: 'assets/works/relic_compass.png', numValue: 2, effect: '潮汐通航检定 +2'),
              GameDataRow(id: 'shop_crystal', name: '潮汐折射晶石', icon: 'assets/works/relic_crystal.png', numValue: 3, effect: '45 银币购入，永久 +3'),
              GameDataRow(id: 'shop_seal', name: '港务局金印', icon: 'assets/works/relic_key.png', numValue: 4, effect: '68 银币购入，交涉 +4'),
            ],
          ),
        ],
        audioTracks: [
          GameAudioAsset(id: 'bgm:caravan', bus: 'music', name: '月潮商港竖琴', file: 'caravan_harp.ogg', duration: '03:05', loop: true, volume: 70),
        ],
      ),
      stageLab: GameStageLabState(bg: 'assets/works/sea.png', ambient: 'embers', shader: 'tidal_atrium'),
    );

    final world = GameWorld(categories: ['商路', '遗物', '规则']);
    world.put(const TextLorebookEntry(id: 'trpg_dock', name: '月潮浅湾税关', category: '商路', content: '所有夜航商队必须通过渡口交涉检定（默认 DC 14），可用策略手牌叠加修正值。', keys: ['渡口', '税官', '银币'], triggerMode: LorebookTriggerMode.keyword));

    return GameProject(
      id: id ?? 'sample_node_trpg_moontide',
      title: '月潮商路 · 骰子与商队',
      description: 'TRPG 跑团示范：复用 TextDiceEngine 实时胜率与分级骰果、可装配交互盒手牌、商店交易子图与 AI-GM 导演。',
      world: world,
      nodeEngine: engine,
    );
  }

  static GameProject blankNodeProject(
    String title, {
    GameGenrePreset genre = GameGenrePreset.gal,
  }) {
    final cleanTitle = title.trim().isEmpty ? '未命名节点作品' : title.trim();
    final engine = GameNodeEngine(
      genre: genre,
      activeLineId: 'L01',
      initialResources: {'affinity': 50, 'resolve': 50},
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'n_in', kind: NodePrimitiveKind.input, title: '玩家交互入口', x: 60, y: 120),
          GameGraphNode(id: 'n_state', kind: NodePrimitiveKind.state, title: '权威状态库', x: 360, y: 120),
          GameGraphNode(id: 'n_stage', kind: NodePrimitiveKind.stage, title: '5 层舞台与声场', x: 660, y: 120),
        ],
        edges: const [
          GameGraphEdge(id: 'e_1', fromNode: 'n_in', fromPort: 'exec', toNode: 'n_stage', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'e_2', fromNode: 'n_state', fromPort: 'read', toNode: 'n_stage', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
      assets: GamePresetAssets(
        chars: [
          GameCharacterAsset(
            id: 'char:lead',
            charId: 'lead',
            name: '主角搭档',
            role: '核心角色',
            defaultSlot: 'rb',
            artwork: 'assets/works/xiu.png',
          ),
        ],
        scenes: [
          GameSceneAsset(
            id: 'bg:opening',
            name: '序章场景',
            artwork: 'assets/works/sea.png',
            ambient: 'none',
          ),
        ],
        scriptLines: [
          GameScriptLine(
            id: 'L01',
            title: '01 · 序章',
            bg: 'assets/works/sea.png',
            speaker: '旁白',
            text: '故事从这里开始。你可以在左侧「剧情与台本」或右侧检查器中直接改写台词、添加分支与角色立绘。',
            sprites: [GameStageSprite(slot: 'rb', charId: 'lead', speaking: true)],
          ),
        ],
      ),
      stageLab: GameStageLabState(bg: 'assets/works/sea.png'),
    );
    return GameProject(
      id: const Uuid().v4(),
      title: cleanTitle,
      description: '由 W.O.F 节点画布引擎驱动的互动作品。',
      world: GameWorld(categories: ['角色', '地点', '规则', '物品']),
      nodeEngine: engine,
    );
  }

  /// Losslessly attaches a runnable `wof-game/2` [GameNodeEngine] onto any
  /// legacy `wof-game/1` [GameProject] without erasing existing scenes/stats.
  static GameNodeEngine upgradeLegacyProject(GameProject legacy) {
    if (legacy.nodeEngine != null) return legacy.nodeEngine!;
    final lines = <GameScriptLine>[];
    final scenes = <GameSceneAsset>[];
    final seenArt = <String>{};

    for (var i = 0; i < legacy.scenes.length; i++) {
      final s = legacy.scenes[i];
      final bg = s.art == null ? '' : 'art:${s.art}';
      if (bg.isNotEmpty && seenArt.add(bg)) {
        scenes.add(GameSceneAsset(id: 'bg:${s.id}', name: s.name, artwork: bg));
      }
      lines.add(
        GameScriptLine(
          id: s.id,
          title: s.name,
          bg: bg,
          speaker: s.name,
          text: s.body,
          choices: [
            for (final c in s.choices.where((c) => c.enabled))
              GameScriptChoice(label: c.label, nextLineId: c.target),
          ],
          endingTitle: legacy.isEnding(s) ? s.name : null,
        ),
      );
    }

    final initialRes = <String, num>{
      for (final st in legacy.stats) st.id: st.initial,
    };

    final upgraded = GameNodeEngine(
      genre: GameGenrePreset.gal,
      activeLineId: legacy.entry.isNotEmpty
          ? legacy.entry
          : (lines.firstOrNull?.id ?? ''),
      initialResources: initialRes,
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'n_in', kind: NodePrimitiveKind.input, title: '旧版场景交互入口', x: 50, y: 110),
          GameGraphNode(id: 'n_branch', kind: NodePrimitiveKind.branch, title: '剧情分支路由', x: 330, y: 110),
          GameGraphNode(id: 'n_state', kind: NodePrimitiveKind.state, title: '继承数值状态库', x: 330, y: 260),
          GameGraphNode(id: 'n_stage', kind: NodePrimitiveKind.stage, title: '5 层舞台渲染', x: 630, y: 170),
        ],
        edges: const [
          GameGraphEdge(id: 'ue1', fromNode: 'n_in', fromPort: 'exec', toNode: 'n_branch', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ue2', fromNode: 'n_branch', fromPort: 'true', toNode: 'n_stage', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ue3', fromNode: 'n_state', fromPort: 'read', toNode: 'n_stage', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
      assets: GamePresetAssets(scenes: scenes, scriptLines: lines),
      stageLab: GameStageLabState(bg: scenes.firstOrNull?.artwork ?? ''),
    );
    legacy.nodeEngine = upgraded;
    return upgraded;
  }
}
