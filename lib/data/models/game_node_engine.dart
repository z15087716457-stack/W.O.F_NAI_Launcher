import 'dart:convert';

import 'package:uuid/uuid.dart';

/// Genre preset governing default creative desk, sample runtime, and Option-B
/// scoped project cover tint (used strictly on artwork/stage/filmstrip surfaces,
/// while the Studio chrome remains unified Geist champagne gold).
enum GameGenrePreset {
  gal('gal', 'Galgame / 视觉小说', 0xFFF2A7BF),
  slg('slg', 'SLG / 策略战棋', 0xFFEE8A62),
  avg('avg', '悬疑 AVG / 探索解谜', 0xFFB8A9F2),
  trpg('trpg', 'TRPG / 跑团检定', 0xFFEFB260),
  custom('custom', '自定义节点工程', 0xFFD9B98C);

  const GameGenrePreset(this.id, this.label, this.defaultTintHex);
  final String id;
  final String label;
  final int defaultTintHex;

  static GameGenrePreset fromId(String? raw) =>
      values.where((v) => v.id == raw).firstOrNull ?? GameGenrePreset.custom;
}

/// Strongly-typed wire/port signal channels in the visual node graph.
enum NodePortType {
  exec('exec', '执行'),
  state('state', '状态'),
  value('value', '数值'),
  ai('ai', 'AI');

  const NodePortType(this.id, this.label);
  final String id;
  final String label;

  static NodePortType fromId(String? raw) =>
      values.where((v) => v.id == raw).firstOrNull ?? NodePortType.exec;
}

/// 11 orthogonal core primitives + 1 drillable Subgraph container.
enum NodePrimitiveKind {
  input('input', 'event', '交互输入', '输入', '点击、选项、格子、旋钮或按键事件入口', 'on(click | choice | tile)'),
  clock('clock', 'event', '回合 / 局部时钟', '时钟', '确定性回合推进，或单节点 60fps 局部 tick(dt)', 'deterministic turn / 60fps QTE'),
  state('state', 'data', '权威状态库', '状态', 'JSON 结构化真值与跨周目持久层（兼容存档/回溯）', 'state.json + persistent.*'),
  branch('branch', 'data', '条件分支', '分支', '按好感、线索、资源或标记分流，驱动世界线分叉', 'if (state.flag >= threshold)'),
  rng('rng', 'data', '可重放随机 / 检定', '随机', '带种子 PRNG 与 d20 / 属性检定，回溯结果一致', 'roll(1d20 + bonus >= dc)'),
  mutate('mutate', 'data', '状态写入事务', '写入', '原子修改数值、背包、地形与世界线检查点', 'patch(state, delta) + snapshot'),
  canvas('canvas', 'render', '2D / 网格画布', '画布', 'Flutter 原生网格棋盘、地图标记、QTE 条与物理图元', 'grid(7x5) / canvas2d layer'),
  ui('ui', 'render', '轻量 UI / HUD', '控件', '资源条、商店、背包、旋钮与 Galgame 控制条', 'hud / shop / dial / backlog'),
  stage('stage', 'render', '5 层舞台与 4 轨声场', '舞台', '直接复用 text_studio 6+1 槽位立绘、6 材质、8 反馈与 4 轨音频', 'Z0~Z4 stage + 6+1 slots + 4-bus'),
  aigm('aigm', 'ext', 'AI-GM / 标准 RP 桥接', 'AI', '接入导演模型即兴演绎，或将子图反向挂载进标准 RP', 'director.judge(state, prompt)'),
  script('script', 'ext', '自定义 JS 逻辑节点', 'JS', '模型或作者自由编写沙盒 JS，接入图执行链', 'function run(ctx) { ... }'),
  subgraph('subgraph', 'ext', '可复用子图容器', '子图', '将多节点机制折叠为黑盒模块；双击钻入编辑，支持挂载标准 RP', 'Subgraph · 双击钻入内部');

  const NodePrimitiveKind(
    this.id,
    this.group,
    this.displayName,
    this.shortLabel,
    this.description,
    this.defaultSummary,
  );

  final String id;
  final String group;
  final String displayName;
  final String shortLabel;
  final String description;
  final String defaultSummary;

  static NodePrimitiveKind fromId(String? raw) =>
      values.where((v) => v.id == raw).firstOrNull ?? NodePrimitiveKind.script;

  List<NodePortDef> get inPorts => switch (this) {
    NodePrimitiveKind.input => const [],
    NodePrimitiveKind.clock => const [NodePortDef('exec', '步进', NodePortType.exec)],
    NodePrimitiveKind.state => const [
      NodePortDef('write', '写入状态', NodePortType.state),
      NodePortDef('value', '写入数值', NodePortType.value),
    ],
    NodePrimitiveKind.branch => const [
      NodePortDef('exec', '进入', NodePortType.exec),
      NodePortDef('state', '读状态', NodePortType.state),
    ],
    NodePrimitiveKind.rng => const [NodePortDef('exec', '投掷', NodePortType.exec)],
    NodePrimitiveKind.mutate => const [
      NodePortDef('exec', '执行', NodePortType.exec),
      NodePortDef('val', '入参', NodePortType.value),
      NodePortDef('state', '读状态', NodePortType.state),
    ],
    NodePrimitiveKind.canvas => const [NodePortDef('state', '渲染状态', NodePortType.state)],
    NodePrimitiveKind.ui => const [NodePortDef('state', '绑定数据', NodePortType.state)],
    NodePrimitiveKind.stage => const [
      NodePortDef('exec', '调度演出', NodePortType.exec),
      NodePortDef('state', '脚本/状态', NodePortType.state),
    ],
    NodePrimitiveKind.aigm => const [
      NodePortDef('exec', '请求导演', NodePortType.exec),
      NodePortDef('state', '上下文', NodePortType.state),
    ],
    NodePrimitiveKind.script => const [
      NodePortDef('exec', '调用', NodePortType.exec),
      NodePortDef('state', '状态', NodePortType.state),
    ],
    NodePrimitiveKind.subgraph => const [
      NodePortDef('exec', '入口', NodePortType.exec),
      NodePortDef('state', '状态', NodePortType.state),
    ],
  };

  List<NodePortDef> get outPorts => switch (this) {
    NodePrimitiveKind.input => const [
      NodePortDef('exec', '触发', NodePortType.exec),
      NodePortDef('payload', '参数', NodePortType.value),
    ],
    NodePrimitiveKind.clock => const [
      NodePortDef('tick', '派发', NodePortType.exec),
      NodePortDef('result', '事务结果', NodePortType.value),
    ],
    NodePrimitiveKind.state => const [NodePortDef('read', '状态快照', NodePortType.state)],
    NodePrimitiveKind.branch => const [
      NodePortDef('true', '满足', NodePortType.exec),
      NodePortDef('false', '否则', NodePortType.exec),
    ],
    NodePrimitiveKind.rng => const [
      NodePortDef('pass', '通过', NodePortType.exec),
      NodePortDef('roll', '点数', NodePortType.value),
    ],
    NodePrimitiveKind.mutate => const [
      NodePortDef('done', '完成', NodePortType.exec),
      NodePortDef('patch', '补丁', NodePortType.state),
    ],
    NodePrimitiveKind.canvas => const [NodePortDef('pick', '选中图元', NodePortType.value)],
    NodePrimitiveKind.ui => const [NodePortDef('action', '控件事件', NodePortType.exec)],
    NodePrimitiveKind.stage => const [NodePortDef('choice', '玩家选择', NodePortType.exec)],
    NodePrimitiveKind.aigm => const [
      NodePortDef('reply', '结构化裁决', NodePortType.ai),
      NodePortDef('patch', '状态建议', NodePortType.state),
    ],
    NodePrimitiveKind.script => const [
      NodePortDef('done', '继续', NodePortType.exec),
      NodePortDef('patch', '输出补丁', NodePortType.state),
    ],
    NodePrimitiveKind.subgraph => const [
      NodePortDef('done', '出口', NodePortType.exec),
      NodePortDef('patch', '状态输出', NodePortType.state),
    ],
  };

  NodePortDef? port(String portId, {required bool output}) =>
      (output ? outPorts : inPorts).where((p) => p.id == portId).firstOrNull;
}

class NodePortDef {
  const NodePortDef(this.id, this.label, this.type);
  final String id;
  final String label;
  final NodePortType type;
}

class GameGraphNode {
  GameGraphNode({
    required this.id,
    required this.kind,
    required this.title,
    this.x = 60,
    this.y = 80,
    String? summary,
    this.code = '',
    this.hook = '',
    this.subgraphRef,
    this.internal,
    Map<String, dynamic>? config,
  }) : summary = summary ?? kind.defaultSummary,
       config = config ?? {};

  factory GameGraphNode.fromJson(Map<String, dynamic> data) {
    final kind = NodePrimitiveKind.fromId(data['kind'] as String?);
    return GameGraphNode(
      id: data['id'] as String? ?? const Uuid().v4(),
      kind: kind,
      title: data['title'] as String? ?? kind.displayName,
      x: (data['x'] as num? ?? 60).toDouble(),
      y: (data['y'] as num? ?? 80).toDouble(),
      summary: data['summary'] as String?,
      code: data['code'] as String? ?? '',
      hook: data['hook'] as String? ?? '',
      subgraphRef: data['subgraphRef'] as String?,
      internal: data['internal'] is Map<String, dynamic>
          ? GameNodeGraph.fromJson(data['internal'] as Map<String, dynamic>)
          : null,
      config: data['config'] is Map
          ? Map<String, dynamic>.from(data['config'] as Map)
          : {},
    );
  }

  final String id;
  final NodePrimitiveKind kind;
  String title;
  double x;
  double y;
  String summary;
  String code;
  String hook;
  String? subgraphRef;
  GameNodeGraph? internal;
  final Map<String, dynamic> config;

  GameGraphNode deepCopy({String? newId}) => GameGraphNode(
    id: newId ?? id,
    kind: kind,
    title: title,
    x: x,
    y: y,
    summary: summary,
    code: code,
    hook: hook,
    subgraphRef: subgraphRef,
    internal: internal?.deepCopy(),
    config: jsonDecode(jsonEncode(config)) as Map<String, dynamic>,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.id,
    'title': title,
    'x': x,
    'y': y,
    if (summary.isNotEmpty) 'summary': summary,
    if (code.isNotEmpty) 'code': code,
    if (hook.isNotEmpty) 'hook': hook,
    if (subgraphRef != null) 'subgraphRef': subgraphRef,
    if (internal != null) 'internal': internal!.toJson(),
    if (config.isNotEmpty) 'config': config,
  };
}

class GameGraphEdge {
  const GameGraphEdge({
    required this.id,
    required this.fromNode,
    required this.fromPort,
    required this.toNode,
    required this.toPort,
    required this.dtype,
  });

  factory GameGraphEdge.fromJson(Map<String, dynamic> data) => GameGraphEdge(
    id: data['id'] as String? ?? const Uuid().v4(),
    fromNode: data['from'] as String? ?? '',
    fromPort: data['fromPort'] as String? ?? '',
    toNode: data['to'] as String? ?? '',
    toPort: data['toPort'] as String? ?? '',
    dtype: NodePortType.fromId(data['dtype'] as String?),
  );

  final String id;
  final String fromNode;
  final String fromPort;
  final String toNode;
  final String toPort;
  final NodePortType dtype;

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': fromNode,
    'fromPort': fromPort,
    'to': toNode,
    'toPort': toPort,
    'dtype': dtype.id,
  };
}

/// Directed, port-typed node graph supporting recursive drillable Subgraphs.
class GameNodeGraph {
  GameNodeGraph({
    List<GameGraphNode>? nodes,
    List<GameGraphEdge>? edges,
  }) : nodes = nodes ?? [],
       edges = edges ?? [];

  factory GameNodeGraph.fromJson(Map<String, dynamic> data) => GameNodeGraph(
    nodes: [
      for (final n in (data['nodes'] as List? ?? const []))
        if (n is Map<String, dynamic>) GameGraphNode.fromJson(n),
    ],
    edges: [
      for (final e in (data['edges'] as List? ?? const []))
        if (e is Map<String, dynamic>) GameGraphEdge.fromJson(e),
    ],
  );

  final List<GameGraphNode> nodes;
  final List<GameGraphEdge> edges;

  GameGraphNode? nodeById(String id) =>
      nodes.where((n) => n.id == id).firstOrNull;

  bool canConnect({
    required String fromNode,
    required String fromPort,
    required String toNode,
    required String toPort,
  }) {
    if (fromNode == toNode) return false;
    final fn = nodeById(fromNode);
    final tn = nodeById(toNode);
    if (fn == null || tn == null) return false;
    final op = fn.kind.port(fromPort, output: true);
    final ip = tn.kind.port(toPort, output: false);
    if (op == null || ip == null || op.type != ip.type) return false;
    final dup = edges.any(
      (e) =>
          e.fromNode == fromNode &&
          e.fromPort == fromPort &&
          e.toNode == toNode &&
          e.toPort == toPort,
    );
    return !dup;
  }

  GameGraphEdge? connect({
    required String fromNode,
    required String fromPort,
    required String toNode,
    required String toPort,
  }) {
    if (!canConnect(
      fromNode: fromNode,
      fromPort: fromPort,
      toNode: toNode,
      toPort: toPort,
    )) {
      return null;
    }
    final op = nodeById(fromNode)!.kind.port(fromPort, output: true)!;
    final edge = GameGraphEdge(
      id: 'e_${const Uuid().v4().substring(0, 8)}',
      fromNode: fromNode,
      fromPort: fromPort,
      toNode: toNode,
      toPort: toPort,
      dtype: op.type,
    );
    edges.add(edge);
    return edge;
  }

  bool disconnect(String edgeId) {
    final before = edges.length;
    edges.removeWhere((e) => e.id == edgeId);
    return edges.length < before;
  }

  bool removeNode(String nodeId) {
    if (nodes.length <= 1) return false;
    final before = nodes.length;
    nodes.removeWhere((n) => n.id == nodeId);
    edges.removeWhere((e) => e.fromNode == nodeId || e.toNode == nodeId);
    return nodes.length < before;
  }

  /// Copies chosen nodes + their internal edges into a reusable Subgraph template
  /// and inserts a new Subgraph node onto this graph.
  ({GameSubgraphTemplate template, GameGraphNode node}) packSubgraph({
    required String name,
    required String genre,
    required List<String> nodeIds,
  }) {
    final chosen = nodeIds.toSet();
    final picked = nodes.where((n) => chosen.contains(n.id)).toList();
    final innerNodes = <GameGraphNode>[];
    final idMap = <String, String>{};
    var minX = double.infinity;
    var minY = double.infinity;
    for (final n in picked) {
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
    }
    if (!minX.isFinite) minX = 0;
    if (!minY.isFinite) minY = 0;
    for (var i = 0; i < picked.length; i++) {
      final src = picked[i];
      final nid = 'sg_n_${i + 1}';
      idMap[src.id] = nid;
      final copy = src.deepCopy(newId: nid)
        ..x = (src.x - minX) + 48
        ..y = (src.y - minY) + 64;
      innerNodes.add(copy);
    }
    if (innerNodes.isEmpty) {
      innerNodes.addAll([
        GameGraphNode(
          id: 'sg_in',
          kind: NodePrimitiveKind.input,
          title: '子图入口',
          x: 48,
          y: 90,
        ),
        GameGraphNode(
          id: 'sg_out',
          kind: NodePrimitiveKind.mutate,
          title: '子图结算',
          x: 340,
          y: 90,
        ),
      ]);
    }
    final innerEdges = <GameGraphEdge>[];
    for (final e in edges) {
      final f = idMap[e.fromNode];
      final t = idMap[e.toNode];
      if (f != null && t != null) {
        innerEdges.add(
          GameGraphEdge(
            id: 'sg_e_${innerEdges.length + 1}',
            fromNode: f,
            fromPort: e.fromPort,
            toNode: t,
            toPort: e.toPort,
            dtype: e.dtype,
          ),
        );
      }
    }
    if (picked.isEmpty && innerNodes.length >= 2) {
      innerEdges.add(
        const GameGraphEdge(
          id: 'sg_e_1',
          fromNode: 'sg_in',
          fromPort: 'exec',
          toNode: 'sg_out',
          toPort: 'exec',
          dtype: NodePortType.exec,
        ),
      );
    }

    final cleanName = name.trim().isEmpty ? '自定义子图模块' : name.trim();
    final template = GameSubgraphTemplate(
      id: 'sg_${const Uuid().v4().substring(0, 8)}',
      name: cleanName,
      genre: genre.trim().isEmpty ? '通用子图' : genre.trim(),
      summary: '${innerNodes.length} 节点封装 · 可跨项目复用并挂载标准 RP',
      rpMountable: true,
      rpHook: '在标准 RP 中调用「$cleanName」结构化规则结算',
      graph: GameNodeGraph(nodes: innerNodes, edges: innerEdges),
    );
    final node = GameGraphNode(
      id: 'n_${const Uuid().v4().substring(0, 8)}',
      kind: NodePrimitiveKind.subgraph,
      title: '子图：$cleanName',
      x: 360 + (nodes.length % 4) * 32,
      y: 230 + (nodes.length % 3) * 28,
      summary: '${innerNodes.length} 节点封装 · 双击钻入内部',
      subgraphRef: template.id,
      internal: template.graph.deepCopy(),
    );
    nodes.add(node);
    return (template: template, node: node);
  }

  GameNodeGraph deepCopy() => GameNodeGraph(
    nodes: [for (final n in nodes) n.deepCopy()],
    edges: [for (final e in edges) e],
  );

  Map<String, dynamic> toJson() => {
    'nodes': [for (final n in nodes) n.toJson()],
    'edges': [for (final e in edges) e.toJson()],
  };
}

class GameSubgraphTemplate {
  GameSubgraphTemplate({
    required this.id,
    required this.name,
    required this.genre,
    required this.summary,
    required this.graph,
    this.rpMountable = true,
    this.rpHook = '',
  });

  factory GameSubgraphTemplate.fromJson(Map<String, dynamic> data) =>
      GameSubgraphTemplate(
        id: data['id'] as String? ?? const Uuid().v4(),
        name: data['name'] as String? ?? '子图',
        genre: data['genre'] as String? ?? '通用',
        summary: data['summary'] as String? ?? '',
        rpMountable: data['rpMountable'] as bool? ?? true,
        rpHook: data['rpHook'] as String? ?? '',
        graph: data['graph'] is Map<String, dynamic>
            ? GameNodeGraph.fromJson(data['graph'] as Map<String, dynamic>)
            : GameNodeGraph(),
      );

  final String id;
  final String name;
  final String genre;
  final String summary;
  final bool rpMountable;
  final String rpHook;
  final GameNodeGraph graph;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'genre': genre,
    'summary': summary,
    'rpMountable': rpMountable,
    'rpHook': rpHook,
    'graph': graph.toJson(),
  };

  static List<GameSubgraphTemplate> builtinLibrary() => [
    GameSubgraphTemplate(
      id: 'sg_gal_stepper',
      name: 'Galgame 剧本步进器',
      genre: 'Galgame / 视觉小说',
      summary: '4 节点封装：台词队列 -> 6+1 槽位说话高亮/压暗 -> Backlog 写入 -> 分支门槛路由',
      rpHook: '在标准 RP 中自动托管双人立绘高亮与已读历史记录',
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'ig_1', kind: NodePrimitiveKind.input, title: '步进 / Auto / Skip 入口', x: 40, y: 80, summary: 'advance(lineIdx, skipRead)'),
          GameGraphNode(id: 'ig_2', kind: NodePrimitiveKind.stage, title: '6+1 槽位说话高亮调度', x: 300, y: 40, summary: 'speaker -> scale(1.03), others dim'),
          GameGraphNode(id: 'ig_3', kind: NodePrimitiveKind.mutate, title: '已读集合与 Backlog 写入', x: 300, y: 210, summary: 'persistent.seenLines.add(id)'),
          GameGraphNode(id: 'ig_4', kind: NodePrimitiveKind.branch, title: '选项门槛与世界线路由', x: 580, y: 120, summary: 'gate(affinity >= 70) -> 真结局'),
        ],
        edges: const [
          GameGraphEdge(id: 'ie_1', fromNode: 'ig_1', fromPort: 'exec', toNode: 'ig_2', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ie_2', fromNode: 'ig_1', fromPort: 'exec', toNode: 'ig_3', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ie_3', fromNode: 'ig_2', fromPort: 'choice', toNode: 'ig_4', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'ie_4', fromNode: 'ig_3', fromPort: 'patch', toNode: 'ig_4', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
    ),
    GameSubgraphTemplate(
      id: 'sg_slg_economy',
      name: 'SLG 据点产收结算',
      genre: 'SLG / 策略战棋',
      summary: '4 节点封装：回合结束触发 -> 统计我方据点 -> 粮草军费产出 -> 写入权威状态库',
      rpHook: '在标准 RP 领主/势力剧本中按章自动结算据点税收与军粮',
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'se_1', kind: NodePrimitiveKind.clock, title: '回合结束触发器', x: 40, y: 100, summary: 'onTurnEnd(turn)'),
          GameGraphNode(id: 'se_2', kind: NodePrimitiveKind.script, title: '据点占领扫描', x: 300, y: 50, summary: 'count(fort.owner == ally)', code: 'function run(ctx) { return { goldDelta: 18, foodDelta: 6 }; }'),
          GameGraphNode(id: 'se_3', kind: NodePrimitiveKind.branch, title: '断粮士气惩罚判定', x: 300, y: 210, summary: 'if (food < 20) morale -= 8'),
          GameGraphNode(id: 'se_4', kind: NodePrimitiveKind.mutate, title: '写入军费/粮草/士气', x: 570, y: 120, summary: 'patch(resources)'),
        ],
        edges: const [
          GameGraphEdge(id: 'see_1', fromNode: 'se_1', fromPort: 'tick', toNode: 'se_2', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'see_2', fromNode: 'se_1', fromPort: 'tick', toNode: 'se_3', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'see_3', fromNode: 'se_2', fromPort: 'patch', toNode: 'se_4', toPort: 'state', dtype: NodePortType.state),
          GameGraphEdge(id: 'see_4', fromNode: 'se_3', fromPort: 'true', toNode: 'se_4', toPort: 'exec', dtype: NodePortType.exec),
        ],
      ),
    ),
    GameSubgraphTemplate(
      id: 'sg_clue_deduct',
      name: '线索交叉推理引擎',
      genre: '悬疑 AVG / 密室推理',
      summary: '3 节点封装：频率/证物入参 -> 交叉比对公式 -> 解锁隐藏真相对话',
      rpHook: '在标准 RP 探案剧本中提供结构化线索板与推理验证',
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'cd_1', kind: NodePrimitiveKind.input, title: '证物与频率组合输入', x: 50, y: 110, summary: 'clues[] + radioMhz'),
          GameGraphNode(id: 'cd_2', kind: NodePrimitiveKind.branch, title: '真相条件交叉比对', x: 320, y: 110, summary: 'has(key, log) && mhz==target'),
          GameGraphNode(id: 'cd_3', kind: NodePrimitiveKind.mutate, title: '解锁隐藏真相分支', x: 590, y: 110, summary: 'state.truthUnlocked = true'),
        ],
        edges: const [
          GameGraphEdge(id: 'cde_1', fromNode: 'cd_1', fromPort: 'exec', toNode: 'cd_2', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'cde_2', fromNode: 'cd_2', fromPort: 'true', toNode: 'cd_3', toPort: 'exec', dtype: NodePortType.exec),
        ],
      ),
    ),
    GameSubgraphTemplate(
      id: 'sg_shop_inv',
      name: '商店交易与背包',
      genre: 'TRPG / 跑团 / 养成',
      summary: '4 节点封装：交易指令 -> 银币库存校验 -> 背包条目增减 -> 刷新商货 HUD',
      rpHook: '在标准 RP 冒险/商旅剧本中直接启用可结算的银币与道具栏',
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'si_1', kind: NodePrimitiveKind.input, title: '购买 / 出售事件', x: 40, y: 100, summary: 'trade(itemId, side)'),
          GameGraphNode(id: 'si_2', kind: NodePrimitiveKind.branch, title: '银币与库存校验', x: 300, y: 60, summary: 'silver >= price'),
          GameGraphNode(id: 'si_3', kind: NodePrimitiveKind.mutate, title: '增减银币与背包清单', x: 560, y: 60, summary: 'inv.push(item); silver -= p'),
          GameGraphNode(id: 'si_4', kind: NodePrimitiveKind.ui, title: '刷新商货 HUD 与提示', x: 560, y: 210, summary: 'toast + sfx.coin'),
        ],
        edges: const [
          GameGraphEdge(id: 'sie_1', fromNode: 'si_1', fromPort: 'exec', toNode: 'si_2', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'sie_2', fromNode: 'si_2', fromPort: 'true', toNode: 'si_3', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'sie_3', fromNode: 'si_3', fromPort: 'patch', toNode: 'si_4', toPort: 'state', dtype: NodePortType.state),
        ],
      ),
    ),
    GameSubgraphTemplate(
      id: 'sg_qte_local',
      name: '60fps 局部实时 QTE',
      genre: '动作演出 / 反应判定',
      summary: '3 节点封装：局部 60fps tick(dt) 光标 -> 命中窗口判定 -> 单次确定性事务回写',
      rpMountable: false,
      rpHook: '用于主图保持确定性时嵌入局部实时手感互动',
      graph: GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'qt_1', kind: NodePrimitiveKind.clock, title: '局部 60fps tick(dt)', x: 50, y: 110, summary: 'ticker cursor 0..100%'),
          GameGraphNode(id: 'qt_2', kind: NodePrimitiveKind.branch, title: '绿区命中判定 (40%~64%)', x: 320, y: 110, summary: '40 <= cursor <= 64'),
          GameGraphNode(id: 'qt_3', kind: NodePrimitiveKind.mutate, title: '提交确定性结果事务', x: 590, y: 110, summary: 'commit(qteWin, bonus)'),
        ],
        edges: const [
          GameGraphEdge(id: 'qte_1', fromNode: 'qt_1', fromPort: 'tick', toNode: 'qt_2', toPort: 'exec', dtype: NodePortType.exec),
          GameGraphEdge(id: 'qte_2', fromNode: 'qt_2', fromPort: 'true', toNode: 'qt_3', toPort: 'exec', dtype: NodePortType.exec),
        ],
      ),
    ),
  ];
}

/* ==========================================================================
   Project-Isolated Preset Asset Models (5 Structured Rows + GameWorld #6)
   ========================================================================== */

class GameCharacterAsset {
  GameCharacterAsset({
    required this.id,
    required this.charId,
    required this.name,
    this.role = '',
    this.defaultSlot = 'rb',
    this.artwork = '',
    this.bio = '',
    this.layeredHeadBody = false,
    List<String>? expressions,
  }) : expressions = expressions ?? [];

  factory GameCharacterAsset.fromJson(Map<String, dynamic> data) =>
      GameCharacterAsset(
        id: data['id'] as String? ?? 'char:new',
        charId: data['charId'] as String? ?? 'char',
        name: data['name'] as String? ?? '',
        role: data['role'] as String? ?? '',
        defaultSlot: data['defaultSlot'] as String? ?? 'rb',
        artwork: data['artwork'] as String? ?? '',
        bio: data['bio'] as String? ?? '',
        layeredHeadBody: data['layeredHeadBody'] as bool? ?? false,
        expressions: List<String>.from(data['expressions'] as List? ?? const []),
      );

  final String id;
  final String charId;
  String name;
  String role;
  String defaultSlot;
  String artwork;
  String bio;
  bool layeredHeadBody;
  final List<String> expressions;

  Map<String, dynamic> toJson() => {
    'id': id,
    'charId': charId,
    'name': name,
    'role': role,
    'defaultSlot': defaultSlot,
    'artwork': artwork,
    'bio': bio,
    if (layeredHeadBody) 'layeredHeadBody': true,
    if (expressions.isNotEmpty) 'expressions': expressions,
  };
}

class GameSceneAsset {
  GameSceneAsset({
    required this.id,
    required this.name,
    required this.artwork,
    this.ambient = 'none',
    this.transition = 'fade',
    this.shader = 'none',
    this.type = 'Z0 舞台底图',
    this.note = '',
  });

  factory GameSceneAsset.fromJson(Map<String, dynamic> data) => GameSceneAsset(
    id: data['id'] as String? ?? 'bg:new',
    name: data['name'] as String? ?? '',
    artwork: data['artwork'] as String? ?? '',
    ambient: data['ambient'] as String? ?? 'none',
    transition: data['transition'] as String? ?? 'fade',
    shader: data['shader'] as String? ?? 'none',
    type: data['type'] as String? ?? 'Z0 舞台底图',
    note: data['note'] as String? ?? '',
  );

  final String id;
  String name;
  String artwork;
  String ambient;
  String transition;
  String shader;
  String type;
  String note;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'artwork': artwork,
    'ambient': ambient,
    'transition': transition,
    'shader': shader,
    'type': type,
    'note': note,
  };
}

class GameStageSprite {
  GameStageSprite({
    required this.slot,
    required this.charId,
    this.speaking = false,
    this.flip = false,
    this.kinematic = 'none',
    this.material = 'none',
    this.fx = '',
  });

  factory GameStageSprite.fromJson(Map<String, dynamic> data) =>
      GameStageSprite(
        slot: data['slot'] as String? ?? 'rb',
        charId: data['charId'] as String? ?? 'lin',
        speaking: data['speaking'] as bool? ?? false,
        flip: data['flip'] as bool? ?? false,
        kinematic: data['kinematic'] as String? ?? 'none',
        material: data['material'] as String? ?? 'none',
        fx: data['fx'] as String? ?? '',
      );

  String slot;
  String charId;
  bool speaking;
  bool flip;
  String kinematic;
  String material;
  String fx;

  GameStageSprite copy() => GameStageSprite(
    slot: slot,
    charId: charId,
    speaking: speaking,
    flip: flip,
    kinematic: kinematic,
    material: material,
    fx: fx,
  );

  Map<String, dynamic> toJson() => {
    'slot': slot,
    'charId': charId,
    if (speaking) 'speaking': true,
    if (flip) 'flip': true,
    if (kinematic != 'none') 'kinematic': kinematic,
    if (material != 'none') 'material': material,
    if (fx.isNotEmpty) 'fx': fx,
  };
}

class GameScriptChoice {
  GameScriptChoice({
    required this.label,
    required this.nextLineId,
    this.tag = '',
    this.wlTitle = '',
    Map<String, num>? delta,
    this.setFlag,
    this.reqStat,
    this.reqMin,
    this.reqFlag,
    this.reqText = '',
  }) : delta = delta ?? {};

  factory GameScriptChoice.fromJson(Map<String, dynamic> data) =>
      GameScriptChoice(
        label: data['label'] as String? ?? '',
        nextLineId: data['next'] as String? ?? '',
        tag: data['tag'] as String? ?? '',
        wlTitle: data['wlTitle'] as String? ?? '',
        delta: {
          for (final e in (data['delta'] as Map? ?? const {}).entries)
            e.key.toString(): (e.value as num? ?? 0),
        },
        setFlag: data['flag'] as String?,
        reqStat: data['reqStat'] as String?,
        reqMin: data['reqMin'] as num?,
        reqFlag: data['reqFlag'] as String?,
        reqText: data['reqText'] as String? ?? '',
      );

  String label;
  String nextLineId;
  String tag;
  String wlTitle;
  final Map<String, num> delta;
  String? setFlag;
  String? reqStat;
  num? reqMin;
  String? reqFlag;
  String reqText;

  bool isAvailable(Map<String, num> resources, Map<String, bool> flags) {
    if (reqStat != null && reqMin != null) {
      if ((resources[reqStat] ?? 0) < reqMin!) return false;
    }
    if (reqFlag != null && flags[reqFlag] != true) return false;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'next': nextLineId,
    if (tag.isNotEmpty) 'tag': tag,
    if (wlTitle.isNotEmpty) 'wlTitle': wlTitle,
    if (delta.isNotEmpty) 'delta': delta,
    if (setFlag != null) 'flag': setFlag,
    if (reqStat != null) 'reqStat': reqStat,
    if (reqMin != null) 'reqMin': reqMin,
    if (reqFlag != null) 'reqFlag': reqFlag,
    if (reqText.isNotEmpty) 'reqText': reqText,
  };
}

class GameScriptLine {
  GameScriptLine({
    required this.id,
    required this.title,
    required this.bg,
    this.bgTransition = 'fade',
    this.ambient = 'none',
    this.shader = 'none',
    this.speaker = '',
    this.text = '',
    List<GameStageSprite>? sprites,
    List<GameScriptChoice>? choices,
    this.nextLineId,
    this.triggerQte = false,
    this.cgUnlock,
    this.endingTitle,
  }) : sprites = sprites ?? [],
       choices = choices ?? [];

  factory GameScriptLine.fromJson(Map<String, dynamic> data) => GameScriptLine(
    id: data['id'] as String? ?? 'L01',
    title: data['title'] as String? ?? data['id'] as String? ?? '段落',
    bg: data['bg'] as String? ?? '',
    bgTransition: data['bgTransition'] as String? ?? 'fade',
    ambient: data['ambient'] as String? ?? 'none',
    shader: data['shader'] as String? ?? 'none',
    speaker: data['speaker'] as String? ?? '',
    text: data['text'] as String? ?? '',
    sprites: [
      for (final s in (data['sprites'] as List? ?? const []))
        if (s is Map<String, dynamic>) GameStageSprite.fromJson(s),
    ],
    choices: [
      for (final c in (data['choices'] as List? ?? const []))
        if (c is Map<String, dynamic>) GameScriptChoice.fromJson(c),
    ],
    nextLineId: data['next'] as String?,
    triggerQte: data['triggerQte'] as bool? ?? false,
    cgUnlock: data['cgUnlock'] as String?,
    endingTitle: data['endingTitle'] as String?,
  );

  final String id;
  String title;
  String bg;
  String bgTransition;
  String ambient;
  String shader;
  String speaker;
  String text;
  final List<GameStageSprite> sprites;
  final List<GameScriptChoice> choices;
  String? nextLineId;
  bool triggerQte;
  String? cgUnlock;
  String? endingTitle;

  bool get isEnding => endingTitle != null && endingTitle!.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'bg': bg,
    'bgTransition': bgTransition,
    'ambient': ambient,
    if (shader != 'none') 'shader': shader,
    'speaker': speaker,
    'text': text,
    'sprites': [for (final s in sprites) s.toJson()],
    if (choices.isNotEmpty) 'choices': [for (final c in choices) c.toJson()],
    if (nextLineId != null) 'next': nextLineId,
    if (triggerQte) 'triggerQte': true,
    if (cgUnlock != null) 'cgUnlock': cgUnlock,
    if (endingTitle != null) 'endingTitle': endingTitle,
  };
}

class GameDataRow {
  GameDataRow({
    required this.id,
    required this.name,
    this.refId = '',
    this.icon = '',
    this.numValue = 0,
    this.numField = 'value',
    this.effect = '',
  });

  factory GameDataRow.fromJson(Map<String, dynamic> data) => GameDataRow(
    id: data['id'] as String? ?? '',
    name: data['name'] as String? ?? '',
    refId: data['refId'] as String? ?? '',
    icon: data['icon'] as String? ?? '',
    numValue: data['num'] as num? ?? 0,
    numField: data['numField'] as String? ?? 'value',
    effect: data['effect'] as String? ?? '',
  );

  final String id;
  String name;
  String refId;
  String icon;
  num numValue;
  String numField;
  String effect;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (refId.isNotEmpty) 'refId': refId,
    if (icon.isNotEmpty) 'icon': icon,
    'num': numValue,
    'numField': numField,
    'effect': effect,
  };
}

class GameDataTable {
  GameDataTable({
    required this.id,
    required this.name,
    this.description = '',
    List<String>? columns,
    List<GameDataRow>? rows,
  }) : columns = columns ?? ['ID', '名称', '数值', '效果说明'],
       rows = rows ?? [];

  factory GameDataTable.fromJson(Map<String, dynamic> data) => GameDataTable(
    id: data['id'] as String? ?? 'table:custom',
    name: data['name'] as String? ?? '数据表',
    description: data['desc'] as String? ?? '',
    columns: List<String>.from(data['columns'] as List? ?? const ['ID', '名称', '数值', '效果说明']),
    rows: [
      for (final r in (data['rows'] as List? ?? const []))
        if (r is Map<String, dynamic>) GameDataRow.fromJson(r),
    ],
  );

  final String id;
  String name;
  String description;
  final List<String> columns;
  final List<GameDataRow> rows;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'desc': description,
    'columns': columns,
    'rows': [for (final r in rows) r.toJson()],
  };
}

class GameAudioAsset {
  GameAudioAsset({
    required this.id,
    required this.bus,
    required this.name,
    required this.file,
    this.duration = '01:00',
    this.loop = true,
    this.volume = 75,
  });

  factory GameAudioAsset.fromJson(Map<String, dynamic> data) => GameAudioAsset(
    id: data['id'] as String? ?? 'bgm:track',
    bus: data['bus'] as String? ?? 'music',
    name: data['name'] as String? ?? '',
    file: data['file'] as String? ?? '',
    duration: data['dur'] as String? ?? '01:00',
    loop: data['loop'] as bool? ?? true,
    volume: (data['vol'] as num? ?? 75).toInt(),
  );

  final String id;
  final String bus;
  String name;
  String file;
  String duration;
  bool loop;
  int volume;

  Map<String, dynamic> toJson() => {
    'id': id,
    'bus': bus,
    'name': name,
    'file': file,
    'dur': duration,
    'loop': loop,
    'vol': volume,
  };
}

class GameCgEntry {
  GameCgEntry({
    required this.id,
    required this.title,
    required this.artwork,
    this.tag = '',
  });

  factory GameCgEntry.fromJson(Map<String, dynamic> data) => GameCgEntry(
    id: data['id'] as String? ?? 'cg_1',
    title: data['title'] as String? ?? '',
    artwork: data['artwork'] as String? ?? '',
    tag: data['tag'] as String? ?? '',
  );

  final String id;
  String title;
  String artwork;
  String tag;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artwork': artwork,
    'tag': tag,
  };
}

class GamePresetAssets {
  GamePresetAssets({
    List<GameCharacterAsset>? chars,
    List<GameSceneAsset>? scenes,
    List<GameScriptLine>? scriptLines,
    List<GameDataTable>? tables,
    List<GameAudioAsset>? audioTracks,
    List<GameCgEntry>? cgGallery,
  }) : chars = chars ?? [],
       scenes = scenes ?? [],
       scriptLines = scriptLines ?? [],
       tables = tables ?? [],
       audioTracks = audioTracks ?? [],
       cgGallery = cgGallery ?? [];

  factory GamePresetAssets.fromJson(Map<String, dynamic> data) =>
      GamePresetAssets(
        chars: [
          for (final c in (data['chars'] as List? ?? const []))
            if (c is Map<String, dynamic>) GameCharacterAsset.fromJson(c),
        ],
        scenes: [
          for (final s in (data['scenes'] as List? ?? const []))
            if (s is Map<String, dynamic>) GameSceneAsset.fromJson(s),
        ],
        scriptLines: [
          for (final l in (data['scriptLines'] as List? ?? const []))
            if (l is Map<String, dynamic>) GameScriptLine.fromJson(l),
        ],
        tables: [
          for (final t in (data['tables'] as List? ?? const []))
            if (t is Map<String, dynamic>) GameDataTable.fromJson(t),
        ],
        audioTracks: [
          for (final a in (data['audioTracks'] as List? ?? const []))
            if (a is Map<String, dynamic>) GameAudioAsset.fromJson(a),
        ],
        cgGallery: [
          for (final g in (data['cgGallery'] as List? ?? const []))
            if (g is Map<String, dynamic>) GameCgEntry.fromJson(g),
        ],
      );

  final List<GameCharacterAsset> chars;
  final List<GameSceneAsset> scenes;
  final List<GameScriptLine> scriptLines;
  final List<GameDataTable> tables;
  final List<GameAudioAsset> audioTracks;
  final List<GameCgEntry> cgGallery;

  GameCharacterAsset? charById(String charId) =>
      chars.where((c) => c.charId == charId || c.id == charId).firstOrNull;

  GameScriptLine? lineById(String lineId) =>
      scriptLines.where((l) => l.id == lineId).firstOrNull;

  Map<String, dynamic> toJson() => {
    'chars': [for (final c in chars) c.toJson()],
    'scenes': [for (final s in scenes) s.toJson()],
    'scriptLines': [for (final l in scriptLines) l.toJson()],
    'tables': [for (final t in tables) t.toJson()],
    'audioTracks': [for (final a in audioTracks) a.toJson()],
    'cgGallery': [for (final g in cgGallery) g.toJson()],
  };
}

class GameStageLabState {
  GameStageLabState({
    this.bg = '',
    this.bgTransition = 'fade',
    this.ambient = 'none',
    this.shader = 'none',
    this.audioFilter = 'none',
    this.activeSlot = 'rb',
    Map<String, GameStageSprite>? slots,
    Map<String, int>? busVolumes,
  }) : slots = slots ?? {},
       busVolumes = busVolumes ??
           {'music': 72, 'ambient': 54, 'sfx': 84, 'voice': 90};

  factory GameStageLabState.fromJson(Map<String, dynamic> data) =>
      GameStageLabState(
        bg: data['bg'] as String? ?? '',
        bgTransition: data['bgTransition'] as String? ?? 'fade',
        ambient: data['ambient'] as String? ?? 'none',
        shader: data['shader'] as String? ?? 'none',
        audioFilter: data['audioFilter'] as String? ?? 'none',
        activeSlot: data['activeSlot'] as String? ?? 'rb',
        slots: {
          for (final e in (data['slots'] as Map? ?? const {}).entries)
            if (e.value is Map<String, dynamic>)
              e.key.toString(): GameStageSprite.fromJson(
                e.value as Map<String, dynamic>,
              ),
        },
        busVolumes: {
          for (final e in (data['busVolumes'] as Map? ?? const {}).entries)
            e.key.toString(): (e.value as num? ?? 75).toInt(),
        },
      );

  String bg;
  String bgTransition;
  String ambient;
  String shader;
  String audioFilter;
  String activeSlot;
  final Map<String, GameStageSprite> slots;
  final Map<String, int> busVolumes;

  Map<String, dynamic> toJson() => {
    'bg': bg,
    'bgTransition': bgTransition,
    'ambient': ambient,
    'shader': shader,
    'audioFilter': audioFilter,
    'activeSlot': activeSlot,
    'slots': {for (final e in slots.entries) e.key: e.value.toJson()},
    'busVolumes': busVolumes,
  };
}

class GamePersistentProgress {
  GamePersistentProgress({
    Set<String>? seenLines,
    Set<String>? unlockedCgs,
    Set<String>? endings,
  }) : seenLines = seenLines ?? {},
       unlockedCgs = unlockedCgs ?? {},
       endings = endings ?? {};

  factory GamePersistentProgress.fromJson(Map<String, dynamic> data) =>
      GamePersistentProgress(
        seenLines: Set<String>.from(data['seenLines'] as List? ?? const []),
        unlockedCgs: Set<String>.from(data['unlockedCgs'] as List? ?? const []),
        endings: Set<String>.from(data['endings'] as List? ?? const []),
      );

  final Set<String> seenLines;
  final Set<String> unlockedCgs;
  final Set<String> endings;

  Map<String, dynamic> toJson() => {
    'seenLines': seenLines.toList(),
    'unlockedCgs': unlockedCgs.toList(),
    'endings': endings.toList(),
  };
}

class GameWorldlineNode {
  GameWorldlineNode({
    required this.id,
    this.parentId,
    required this.title,
    this.tag = '分叉',
    this.summary = '',
    this.note = '',
    this.starred = false,
    this.timestamp = '',
    Map<String, dynamic>? snapshot,
  }) : snapshot = snapshot ?? {};

  factory GameWorldlineNode.fromJson(Map<String, dynamic> data) =>
      GameWorldlineNode(
        id: data['id'] as String? ?? const Uuid().v4(),
        parentId: data['parentId'] as String?,
        title: data['title'] as String? ?? '',
        tag: data['tag'] as String? ?? '分叉',
        summary: data['summary'] as String? ?? '',
        note: data['note'] as String? ?? '',
        starred: data['starred'] as bool? ?? false,
        timestamp: data['timestamp'] as String? ?? '',
        snapshot: data['snapshot'] is Map
            ? Map<String, dynamic>.from(data['snapshot'] as Map)
            : {},
      );

  final String id;
  final String? parentId;
  String title;
  String tag;
  String summary;
  String note;
  bool starred;
  String timestamp;
  final Map<String, dynamic> snapshot;

  Map<String, dynamic> toJson() => {
    'id': id,
    if (parentId != null) 'parentId': parentId,
    'title': title,
    'tag': tag,
    'summary': summary,
    if (note.isNotEmpty) 'note': note,
    if (starred) 'starred': true,
    if (timestamp.isNotEmpty) 'timestamp': timestamp,
    'snapshot': snapshot,
  };
}

/// Complete `wof-game/2` Visual Node-Graph Engine payload stored cleanly on
/// `GameProject.nodeEngine` without breaking existing `wof-game/1` projects.
class GameNodeEngine {
  GameNodeEngine({
    this.genre = GameGenrePreset.gal,
    this.tintHex,
    GameNodeGraph? graph,
    GamePresetAssets? assets,
    GameStageLabState? stageLab,
    GamePersistentProgress? persistent,
    List<GameWorldlineNode>? worldlines,
    this.currentWorldlineId = '',
    this.activeLineId = '',
    Map<String, num>? initialResources,
    this.runtimeSeed = 20261219,
    List<GameSubgraphTemplate>? subgraphs,
    List<String>? rpMountedSubgraphs,
    Map<String, dynamic>? customState,
  }) : graph = graph ?? GameNodeGraph(),
       assets = assets ?? GamePresetAssets(),
       stageLab = stageLab ?? GameStageLabState(),
       persistent = persistent ?? GamePersistentProgress(),
       worldlines = worldlines ?? [],
       initialResources = initialResources ?? {},
       subgraphs = subgraphs ?? GameSubgraphTemplate.builtinLibrary(),
       rpMountedSubgraphs = rpMountedSubgraphs ?? ['sg_gal_stepper'],
       customState = customState ?? {};

  factory GameNodeEngine.fromJson(Map<String, dynamic> data) => GameNodeEngine(
    genre: GameGenrePreset.fromId(data['genre'] as String?),
    tintHex: data['tintHex'] as int?,
    graph: data['graph'] is Map<String, dynamic>
        ? GameNodeGraph.fromJson(data['graph'] as Map<String, dynamic>)
        : GameNodeGraph(),
    assets: data['assets'] is Map<String, dynamic>
        ? GamePresetAssets.fromJson(data['assets'] as Map<String, dynamic>)
        : GamePresetAssets(),
    stageLab: data['stageLab'] is Map<String, dynamic>
        ? GameStageLabState.fromJson(data['stageLab'] as Map<String, dynamic>)
        : GameStageLabState(),
    persistent: data['persistent'] is Map<String, dynamic>
        ? GamePersistentProgress.fromJson(
            data['persistent'] as Map<String, dynamic>,
          )
        : GamePersistentProgress(),
    worldlines: [
      for (final w in (data['worldlines'] as List? ?? const []))
        if (w is Map<String, dynamic>) GameWorldlineNode.fromJson(w),
    ],
    currentWorldlineId: data['currentWorldlineId'] as String? ?? '',
    activeLineId: data['activeLineId'] as String? ?? '',
    initialResources: {
      for (final e in (data['initialResources'] as Map? ?? const {}).entries)
        e.key.toString(): (e.value as num? ?? 0),
    },
    runtimeSeed: (data['runtimeSeed'] as num? ?? 20261219).toInt(),
    subgraphs: data['subgraphs'] is List
        ? [
            for (final sg in (data['subgraphs'] as List))
              if (sg is Map<String, dynamic>)
                GameSubgraphTemplate.fromJson(sg),
          ]
        : GameSubgraphTemplate.builtinLibrary(),
    rpMountedSubgraphs: List<String>.from(
      data['rpMountedSubgraphs'] as List? ?? const ['sg_gal_stepper'],
    ),
    customState: data['customState'] is Map
        ? Map<String, dynamic>.from(data['customState'] as Map)
        : {},
  );

  GameGenrePreset genre;
  int? tintHex;
  final GameNodeGraph graph;
  final GamePresetAssets assets;
  final GameStageLabState stageLab;
  final GamePersistentProgress persistent;
  final List<GameWorldlineNode> worldlines;
  String currentWorldlineId;
  String activeLineId;
  final Map<String, num> initialResources;
  int runtimeSeed;
  final List<GameSubgraphTemplate> subgraphs;
  final List<String> rpMountedSubgraphs;
  final Map<String, dynamic> customState;

  int get effectiveTintHex => tintHex ?? genre.defaultTintHex;

  /// Collects any `art:<hash>` or local artwork digests referenced inside preset assets.
  Iterable<String> get referencedArtworks sync* {
    String? digestOf(String raw) {
      if (raw.startsWith('art:')) return raw.substring(4);
      if (raw.isEmpty || raw.startsWith('assets/') || raw.contains('/')) {
        return null;
      }
      return raw;
    }

    for (final c in assets.chars) {
      final d = digestOf(c.artwork);
      if (d != null) yield d;
    }
    for (final s in assets.scenes) {
      final d = digestOf(s.artwork);
      if (d != null) yield d;
    }
    for (final g in assets.cgGallery) {
      final d = digestOf(g.artwork);
      if (d != null) yield d;
    }
  }

  Map<String, dynamic> toJson() => {
    'schema': 'wof-game/2',
    'genre': genre.id,
    if (tintHex != null) 'tintHex': tintHex,
    'graph': graph.toJson(),
    'assets': assets.toJson(),
    'stageLab': stageLab.toJson(),
    'persistent': persistent.toJson(),
    'worldlines': [for (final w in worldlines) w.toJson()],
    'currentWorldlineId': currentWorldlineId,
    'activeLineId': activeLineId,
    'initialResources': initialResources,
    'runtimeSeed': runtimeSeed,
    'subgraphs': [for (final s in subgraphs) s.toJson()],
    'rpMountedSubgraphs': rpMountedSubgraphs,
    if (customState.isNotEmpty) 'customState': customState,
  };
}
