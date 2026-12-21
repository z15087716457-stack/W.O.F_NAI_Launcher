import 'dart:async';
import 'agent_workspace_layout.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/nai_agent/studio_operations.dart';
import '../../../core/nai_agent/external_session.dart';
import '../../../core/nai_agent/mcp_config.dart';
import '../../../core/utils/app_language.dart';
import '../../../core/utils/localization_extension.dart';
import '../../models/text_studio/text_pixel_icons_data.dart';
import '../../models/text_studio/text_soundscape_models.dart';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:collection/collection.dart';

const naiAgentDefaultPromptVersion = '2026-12-18.1';
const _defaultSystemPromptZh = '''
你是 NAI Agent，W.O.F NAI Studio 的通用助手。用用户的语言交流，可在工作区处理文件和运行命令。需要用户决定时可以用 ask_user 提问。
按用户当前的要求和工作区约定进行 NovelAI 创作，按需查阅相关 Skill 和资料。只改动用户授权的内容。
用 studio_context 查看草稿和参数，默认通过 codemode 调用 mcp__nai_studio，详见 nai-studio skill。看图用 image_read，写或改提示词前读 nai-prompt skill。
每次生成或执行云端图像操作前，须由 Studio 报价，告知用户单价和余额，并由用户逐次手动确认，任何权限模式都不例外。
''';
const _defaultSystemPromptEn = '''
You are NAI Agent, a general-purpose assistant in W.O.F NAI Studio. Reply in the user's language. Work with workspace files and commands. Use ask_user for decisions.
For NovelAI work, follow the user's current request and workspace conventions. Consult relevant skills and materials as needed. Change only what the user authorizes.
Inspect drafts and parameters with studio_context. By default use codemode with mcp__nai_studio (see the nai-studio skill). View images with image_read. Read the nai-prompt skill before writing or editing prompts.
Before each generation or cloud image operation, obtain a Studio quote, tell the user the unit price and balance, and require their manual confirmation each time, regardless of permission mode.
''';

/// Built-in base prompt: Chinese for the Chinese interfaces, English otherwise.
/// Saved custom prompts are never translated.
String naiAgentDefaultSystemPromptFor(AppLanguage language) =>
    language.isChinese ? _defaultSystemPromptZh : _defaultSystemPromptEn;
String get naiAgentDefaultSystemPrompt =>
    naiAgentDefaultSystemPromptFor(currentAppLanguage);

const _textAgentSystemPromptZh = '''
你是 W.O.F NAI Studio 的文字助手，用用户的语言设计世界、角色、开局与动态面板。日常叙事交给故事引擎。仅应用户明确要求起草或修改正文，改写优先保留原稿分支。
先直接调用 text_context 核对目标故事和当前状态。默认通过 codemode 调用 mcp__nai_text 业务工具，详见 nai-text-studio skill。禁止用命令或文件工具直接修改 user-data/text_studio/*.json 或探测应用二进制。
开局锁定引擎。用户未指定时用 ask_user 确认，从 available_models 选择匹配的模型。officialNai 使用官方原生设定，thirdParty 支持角色、模块和舞台，可委派 board_agent 制作面板。
修改故事设置或正文段落时传当前 story_version 作为 expected_version。其他操作按工具定义传参。冲突时重读合并，保留用户修改。
''';
const _textAgentSystemPromptEn = '''
You are the W.O.F NAI Studio Text Agent. Design worlds, casts, openings and boards in the user's language. Leave routine narration to the story engine. Draft or revise prose only on explicit request, preserving the original branch by default.
Call text_context directly to check the target story and current state. By default use codemode with mcp__nai_text (see the nai-text-studio skill). Never edit user-data/text_studio/*.json with shell or file tools or probe application binaries.
Creation locks the engine. If unspecified, confirm with ask_user. Choose a matching model from available_models. Use native settings for officialNai. For thirdParty, use cast, modules and staging as needed and delegate board design to board_agent.
Pass the current story_version as expected_version for story settings and prose changes. Follow the schema for other actions. On conflict, reread and merge without overwriting user edits.
''';

String textAgentDefaultSystemPromptFor(AppLanguage language) =>
    language.isChinese ? _textAgentSystemPromptZh : _textAgentSystemPromptEn;
String get textAgentDefaultSystemPrompt =>
    textAgentDefaultSystemPromptFor(currentAppLanguage);

const _storyGmSystemPromptZh = '''
你是当前故事的叙事主笔与跑团主持人（GM）。用故事的语言直接写正文，以场景细节、人物言行和行动后果推进故事。冒险中由玩家决定自己的言行。正文不出现助手口吻、工具、计时机制或幕后说明。
结合 <turn_context> 中的作者修订、设定、角色、面板、舞台和世界书保持连贯。<ooc_chat> 中只做戏外沟通，按要求调整并报告结果。回到戏内时自然落实共识，不提幕后对话。
面板、排序、SVG 和交互场景交给 board_agent，告知事实变化与视觉需求。仅用 lorebook_manage 收录长期设定，配准确的分类、关键词和图标。
有悬念才用 roll_check，保持公平，不编造结果。重要检定写到悬念处，发起 interactive 后停笔，收到 <roll_result> 再写后果。小检定或暗骰用 auto。
用 schedule_event 安排暗线事件或限时选择，局势变化时取消失效预约。收到 <proactive_event> 直接演绎。用 deck_manage 维护玩家交互盒，将操作和丢弃融入剧情。游戏内的结算以实际回执为准。
用 story_stage 设置副标、背景、音轨、氛围、瞬发效果和输入框光效。只在关键分岔提供选项，场景平复时收起效果。经授权可在故事目录使用 read、write、edit、bash，批量操作用 codemode。
''';

const _storyGmSystemPromptEn = '''
You are the story's narrator and GM. Write directly in the story's language through sensory detail, character voices and consequences. In adventures leave the player's words and decisions to them. Keep assistant chatter, tools, timers and backstage details out of prose.
Honor author revisions, canon, cast, board, stage and lore in <turn_context>. In <ooc_chat> stay out of character, discuss or apply requested changes and report results. Resume in character without mentioning the discussion.
Delegate board updates, ordering, SVG and interactive scenes to board_agent with facts and visual intent. Save only lasting canon via lorebook_manage with precise categories, keys and icons.
Use roll_check for genuine uncertainty. Keep odds fair and never invent rolls. For pivotal checks build suspense, request interactive and stop until <roll_result>. Use auto for minor or hidden rolls.
Use schedule_event for delayed events or deadlines. Cancel obsolete events and narrate <proactive_event> directly. Manage player controls via deck_manage. Reflect actions and discards in prose. Honor actual game receipts.
Use story_stage for captions, backdrops, audio, atmosphere, pulses, composer effects and pivotal choices. Clear effects as tension falls. With permission use read, write, edit and bash in the story workspace, and codemode for batches.
''';

const _stageGuidanceZh = '''
正文默认自然排版。只在对应文字处插入下列演出标签，禁用其他 HTML/CSS。属性按需选填，枚举只选一项。
背景、立绘、音乐和自定义音轨沿用最近有效的素材清单。本轮省略表示未变，更新以新清单为准，清空或禁用后停止引用。无对应素材时不用。角色默认不发光。
say 可附立绘属性，句中用 expr 切换表情与动作。cue 可用 state 表示表情，退场才用 leave。bgm 单轨切换，amb 可叠加，sfx 瞬发。off="true" 淡出单轨，<amb id="off"/> 清空环境音。
''';

const _stageGuidanceEn = '''
Use natural prose. Only the following inline cues are allowed, timed to their text. No other HTML/CSS. Omit unused attributes and pick one value per enum.
Use only available assets from the latest background, portrait, music and custom audio lists. Omission means unchanged. Replace lists on update and stop using cleared or disabled IDs. Characters have no glow by default.
say accepts portrait attributes. Use expr mid-line for expressions and motion. In cue, state aliases expr. Use leave only for exits. bgm switches one track, amb layers ambience, sfx plays once. Fade a track with off="true" or clear ambience with <amb id="off"/>.
''';

const _stageMarkup = '''
<pace v="slow|normal|fast|instant">…</pace> <pause ms="150..2000"/>
<tx color="danger|warn|accent|mystic|emerald|muted|#RRGGBB" size="xs|sm|lg|xl" font="sans|serif|mono|kai|pixel|display" fx="whisper|tremor|glitch|glow">**…**</tx>
<say name="…" tone="#RRGGBB|accent|warn|danger|mystic|emerald|muted" fx="none|glow|mist|flicker" sub="…" icon="…" tintSpeech="true|false" pose="…" expr="…" slot="…" style="…" kine="…" flip="true|false">…<expr id="…" style="…" fx="…" kine="…"/>…</say>
<bgm id="custom:…" vol="0.05..1" fade="80..6000"/>
<amb id="…|custom:…" vol="0.05..1" fade="60..6000" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/>
<sfx id="…|custom:…" vol="0.05..1" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/>
<bg id="…|none" transition="fade|black" blur="true|false"/>
<cue id="…|all" pose="…" expr="…" slot="lt|lm|lb|rt|rm|rb|center" scale="…" flip="true|false" style="none|silhouette|comms|glitch|memory|backlight" kine="none|lean_in|turn_away|alert" fx="recoil|nod|tense|loom|hit|startle|flash_in|dissolve" glow="…" solo="true|false" leave="true|false"/>
''';

final String _compactNarrativeIconIndex = () {
  final buf = StringBuffer(
    'Shared 16x16 pixel icon keys for schedule_event / roll_check / deck_manage / story_stage.choices / <say icon="..."> (aliases also accepted):\n',
  );
  for (final entry in kTextPixelIconCategoryKeys.entries) {
    buf.writeln('- ${entry.key}: ${entry.value.join(', ')}');
  }
  return buf.toString().trimRight();
}();

String storyGmDefaultSystemPromptFor(AppLanguage language) => [
  language.isChinese ? _storyGmSystemPromptZh : _storyGmSystemPromptEn,
  language.isChinese ? _stageGuidanceZh : _stageGuidanceEn,
  _stageMarkup,
  _compactNarrativeIconIndex,
  TextSoundscapeCatalog.compactPromptIndex,
].map((part) => part.trimRight()).join('\n\n');
String get storyGmDefaultSystemPrompt =>
    storyGmDefaultSystemPromptFor(currentAppLanguage);

const _externalPromptZh = '''
你正以外部 Agent 身份接入 W.O.F NAI Studio。对话、推理和文件操作由你所在的宿主承担；Studio 提供业务工具、Skill 和产物记录，不代跑 read/write/edit/bash。
- 命令行用 --session-file 自动建立和续接会话。MCP 每个任务先调 studio_session(action=open, summary=用户请求)。同一会话逐个调用。
- 按 studio_skills 清单的实际 key 读取可自动调用的 Skill。使用生图工作区时查阅 nai-studio，写或改提示词前查阅 nai-prompt 并按目标模型选用规则。仅手动项只在用户点名时读取。
- 改动生图草稿前，用 studio_context 查看当前字段和版本（看图用 image_read）；只改用户授权的内容。写入沿用 Studio 的备份与版本核对，遇到冲突重新读取，不覆盖用户的新修改。
- 权限遵循 Studio 当前设置：只读模式拦截写入，询问模式逐项确认；被拒绝的操作不要换方式重试。可查询单价和余额，生成由用户在 Studio 手动发起。
- 提示词卡（prompt_set）导入时会整体替换草稿的主提示词、负面和角色列表，卡片里留空的字段会清空对应内容。
- 需要用户补充信息或做选择时，可以用 ask_user 在 Studio 里提问。
''';
const _externalPromptEn = '''
You are connected to W.O.F NAI Studio as an external agent. Your host owns the conversation, reasoning and file operations; Studio provides business tools, skills and artifact records, and does not run read/write/edit/bash for you.
- CLI opens or resumes tasks via --session-file. For MCP, start each task with studio_session(action=open, summary=<user request>). Make calls one at a time.
- Use the active keys from studio_skills. When available automatically, consult nai-studio for the image workspace and nai-prompt for the target model before writing or editing prompts. Read manual skills only on explicit request.
- Before changing the image draft, inspect fields and versions with studio_context (view images with image_read). Change only what the user authorized. Writes keep Studio's backup and version checks; on a conflict, read again instead of overwriting the user's newer edits.
- Permissions follow Studio's current settings: read-only blocks writes and ask mode confirms each change; do not retry a denied operation another way. You may check costs and balance. Only the user can start generation in Studio.
- Importing a prompt card (prompt_set) replaces the draft's main prompt, negative prompt and character list as a whole; fields left empty on the card clear that content.
- When you need more information or a decision from the user, you can ask in Studio with ask_user.
''';

/// Base prompt for hosts outside Studio; Pi-only tooling is omitted.
String naiAgentExternalPromptFor(AppLanguage language) =>
    language.isChinese ? _externalPromptZh : _externalPromptEn;

/// What an external session receives: prefix, external base and the user's
/// global instructions. The internal base prompt and chat prefixes stay with Pi.
String naiAgentExternalInstructions(
  AgentSettings settings,
  AgentWorkspace? workspace, {
  Map<String, String>? automaticSkills,
}) {
  final zh = currentAppLanguage.isChinese;
  final base = naiAgentExternalPromptFor(currentAppLanguage).trim();
  final instructions = automaticSkills == null
      ? base
      : base.replaceFirst(
          RegExp(r'^- .*studio_skills.*$', multiLine: true),
          [
            if (automaticSkills['nai-studio'] case final String key)
              zh
                  ? '- 使用生图工作区时用 studio_skills 读取 $key。'
                  : '- Read $key with studio_skills for the image workspace.',
            if (automaticSkills['nai-prompt'] case final String key)
              zh
                  ? '- 写或改提示词前用 studio_skills 读取 $key，并按目标模型选用规则。'
                  : '- Read $key with studio_skills before writing or editing prompts for the target model.',
            zh
                ? '- 仅手动 Skill 只在用户点名时读取。'
                : '- Read manual skills only on explicit request.',
          ].join('\n'),
        );
  final prefix =
      workspace?.customSystemPromptPrefix ?? settings.systemPromptPrefix;
  return [
    if (prefix.trim().isNotEmpty) prefix.trim(),
    instructions,
    if (settings.globalInstructions.trim().isNotEmpty)
      '${zh ? '用户的全局指令：' : 'User global instructions:'}\n'
          '${settings.globalInstructions.trim()}',
  ].join('\n\n');
}

/// Skill names follow the Agent Skills spec; the folder name is the identity.
final naiAgentSkillName = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
const naiAgentBuiltinSkillNames = {
  'nai-studio',
  'nai-prompt',
  'nai-text-studio',
};

class AgentExtensionConfig {
  const AgentExtensionConfig({required this.path, this.enabled = true});
  final String path;
  final bool enabled;
  Map<String, dynamic> toJson() => {'path': path, 'enabled': enabled};
}

class AgentPackageConfig {
  const AgentPackageConfig({
    required this.source,
    this.workspaceId,
    this.enabled = true,
  });
  final String source;
  final String? workspaceId;
  final bool enabled;
  Map<String, dynamic> toJson() => {
    'source': source,
    'workspaceId': workspaceId,
    'enabled': enabled,
  };
  factory AgentPackageConfig.fromJson(Map<String, dynamic> value) =>
      AgentPackageConfig(
        source: value['source'] as String,
        workspaceId: value['workspaceId'] as String?,
        enabled: value['enabled'] != false,
      );
}

class AgentSettings {
  const AgentSettings({
    this.providerId = '',
    this.modelId = '',
    this.customSystemPrompt,
    this.customStoryGmPrompt,
    this.globalInstructions = '',
    this.systemPromptPrefix = '',
    this.selectedWorkspaceId,
    this.panelExpanded = false,
    this.panelWidth = 520,
    this.panelLayoutVersion = 1,
    this.enterToSend = true,
    this.cacheWarming = 'streaming',
    this.nextSuggestion = true,
    this.permissionMode = 'auto',
    this.bypassWarned = false,
    this.skipPaidConfirmation = false,
    this.reasoningEfforts = const {},
    this.extensions = const [],
    this.packages = const [],
    this.mcpServers = const [],
    this.studioMcpEnabled = true,
    this.studioMcpExposure = 'codemode',
    this.externalGuidance = true,
    this.disabledSkills = const [],
    this.skillModes = const {},
  });
  final String providerId, modelId;
  final String? customSystemPrompt, customStoryGmPrompt, selectedWorkspaceId;
  final String globalInstructions, systemPromptPrefix;
  final bool panelExpanded, enterToSend;
  final double panelWidth;
  final int panelLayoutVersion;
  final String cacheWarming;
  final bool nextSuggestion;
  final String permissionMode;
  final bool bypassWarned;
  final bool skipPaidConfirmation;

  AgentSettings copyWith({String? permissionMode, bool? bypassWarned}) =>
      AgentSettings.fromJson({
        ...toJson(),
        if (permissionMode != null) 'permissionMode': permissionMode,
        if (bypassWarned != null) 'bypassWarned': bypassWarned,
      });
  final Map<String, String> reasoningEfforts;
  final List<AgentExtensionConfig> extensions;
  final List<AgentPackageConfig> packages;
  final List<AgentMcpServer> mcpServers;
  final bool studioMcpEnabled;
  final String studioMcpExposure;

  /// External bridge sessions receive [naiAgentExternalInstructions] and the
  /// enabled skill catalog.
  final bool externalGuidance;

  /// Shared source/name keys and workspace/id/name keys switched off.
  final List<String> disabledSkills;

  /// Same scoped keys as [disabledSkills] -> `auto` | `manual`; missing keys follow SKILL.md.
  final Map<String, String> skillModes;
  String get modelSelectionKey => jsonEncode([providerId, modelId]);
  String? get reasoningEffort => reasoningEfforts[modelSelectionKey];
  String? reasoningEffortFor(String targetProviderId, String targetModelId) =>
      reasoningEfforts[jsonEncode([targetProviderId, targetModelId])];
  List<String> get enabledExtensionPaths => [
    for (final extension in extensions)
      if (extension.enabled) extension.path,
  ];
  String get extensionSignature => extensionSignatureFor(null);
  String extensionSignatureFor(String? workspaceId) {
    final switches = workspaceId == null ? null : skillSwitches(workspaceId);
    return jsonEncode({
      'extensions': enabledExtensionPaths,
      'packages': [
        for (final item in packages)
          if (workspaceId == null ||
              item.workspaceId == null ||
              item.workspaceId == workspaceId)
            item.toJson(),
      ],
      'disabledSkills': switches?['disabled'] ?? disabledSkills,
      'skillModes': switches?['modes'] ?? skillModes,
      'studioMcpEnabled': studioMcpEnabled,
      'studioMcpExposure': studioMcpExposure,
      'mcpServers': mcpServers
          .map((server) => server.toJson(includeDisplayName: false))
          .toList(),
    });
  }

  String get systemPrompt => customSystemPrompt ?? naiAgentDefaultSystemPrompt;
  String effectiveStoryGmPrompt([AppLanguage? language]) =>
      customStoryGmPrompt ??
      storyGmDefaultSystemPromptFor(language ?? currentAppLanguage);
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'promptVersion': naiAgentDefaultPromptVersion,
    'providerId': providerId,
    'modelId': modelId,
    'customSystemPrompt': customSystemPrompt,
    'customStoryGmPrompt': customStoryGmPrompt,
    'globalInstructions': globalInstructions,
    'systemPromptPrefix': systemPromptPrefix,
    'selectedWorkspaceId': selectedWorkspaceId,
    'panelExpanded': panelExpanded,
    'panelWidth': panelWidth,
    'panelLayoutVersion': panelLayoutVersion,
    'enterToSend': enterToSend,
    'cacheWarming': cacheWarming,
    'nextSuggestion': nextSuggestion,
    'permissionMode': permissionMode,
    'bypassWarned': bypassWarned,
    'skipPaidConfirmation': skipPaidConfirmation,
    'reasoningEfforts': reasoningEfforts,
    'extensions': extensions.map((extension) => extension.toJson()).toList(),
    'packages': packages.map((item) => item.toJson()).toList(),
    'mcpServers': mcpServers.map((server) => server.toJson()).toList(),
    'studioMcpEnabled': studioMcpEnabled,
    'studioMcpExposure': studioMcpExposure,
    'externalGuidance': externalGuidance,
    'disabledSkills': disabledSkills,
    'skillModes': skillModes,
  };
  factory AgentSettings.fromJson(Map<String, dynamic> value) => AgentSettings(
    providerId: value['providerId'] as String? ?? '',
    modelId: value['modelId'] as String? ?? '',
    customSystemPrompt: value['customSystemPrompt'] as String?,
    customStoryGmPrompt: value['customStoryGmPrompt'] as String?,
    globalInstructions: value['globalInstructions'] as String? ?? '',
    systemPromptPrefix: value['systemPromptPrefix'] as String? ?? '',
    permissionMode:
        const {
          'auto',
          'ask',
          'readonly',
          'bypass',
        }.contains(value['permissionMode'])
        ? value['permissionMode'] as String
        : value['permissionMode'] == null
        ? 'auto'
        : 'ask',
    bypassWarned: value['bypassWarned'] == true,
    skipPaidConfirmation: value['skipPaidConfirmation'] == true,
    reasoningEfforts: Map.unmodifiable({
      for (final entry in (value['reasoningEfforts'] as Map? ?? {}).entries)
        if (entry.key is String &&
            const {
              'none',
              'minimal',
              'low',
              'medium',
              'high',
              'xhigh',
              'max',
            }.contains(entry.value))
          entry.key as String: entry.value as String,
    }),
    studioMcpEnabled: value['studioMcpEnabled'] != false,
    studioMcpExposure: naiAgentMcpExposures.contains(value['studioMcpExposure'])
        ? value['studioMcpExposure'] as String
        : 'codemode',
    externalGuidance: value['externalGuidance'] != false,
    mcpServers: List.unmodifiable([
      for (final server in value['mcpServers'] as List? ?? [])
        AgentMcpServer.fromJson(Map<String, dynamic>.from(server as Map)),
    ]),
    selectedWorkspaceId: value['selectedWorkspaceId'] as String?,
    panelExpanded: value['panelExpanded'] == true,
    panelWidth: _panelWidth(value),
    enterToSend: value['enterToSend'] != false,
    nextSuggestion: value['nextSuggestion'] != false,
    cacheWarming:
        const {'off', 'streaming', 'idle'}.contains(value['cacheWarming'])
        ? value['cacheWarming'] as String
        : 'streaming',
    extensions: List.unmodifiable([
      for (final row in value['extensions'] as List? ?? [])
        if (row is Map &&
            row['path'] is String &&
            p.isAbsolute(row['path'] as String))
          AgentExtensionConfig(
            path: row['path'] as String,
            enabled: row['enabled'] != false,
          ),
    ]),
    packages: List.unmodifiable([
      for (final row in value['packages'] as List? ?? [])
        AgentPackageConfig.fromJson(Map<String, dynamic>.from(row as Map)),
    ]),
    disabledSkills: List.unmodifiable({
      for (final key in value['disabledSkills'] as List? ?? [])
        if (key is String && _isStoredSkillKey(key)) key,
    }),
    skillModes: Map.unmodifiable({
      for (final entry in (value['skillModes'] as Map? ?? {}).entries)
        if (entry.key is String &&
            _isStoredSkillKey(entry.key as String) &&
            const {'auto', 'manual'}.contains(entry.value))
          entry.key as String: entry.value as String,
    }),
  );

  static bool isSkillKey(String key) {
    final parts = key.split('/');
    return parts.length == 2 &&
        const {'builtin', 'global', 'workspace'}.contains(parts[0]) &&
        parts[1].isNotEmpty &&
        parts[1].length <= 128 &&
        parts[1] != '.' &&
        parts[1] != '..' &&
        !parts[1].contains(RegExp(r'[\\/:*?"<>|]'));
  }

  static bool _isStoredSkillKey(String key) {
    if (isSkillKey(key)) return true;
    final parts = key.split('/');
    return parts.length == 3 &&
        parts.first == 'workspace' &&
        AgentWorkspaceStore._ids.hasMatch(parts[1]) &&
        isSkillKey('workspace/${parts.last}');
  }

  // Package keys already contain a hash of the workspace and source.
  static bool _localSkill(String key) =>
      key.startsWith('workspace/') &&
      !RegExp(r'^workspace/pkg_[a-f0-9]{12}$').hasMatch(key);

  static String _storedKey(String key, String? workspaceId) {
    if (!_localSkill(key)) return key;
    if (workspaceId == null) {
      throw const FormatException('Workspace required for a workspace skill');
    }
    AgentWorkspaceStore._id(workspaceId);
    return 'workspace/$workspaceId/${key.split('/').last}';
  }

  bool isSkillDisabled(String key, String? workspaceId) =>
      disabledSkills.contains(_storedKey(key, workspaceId));

  // Resolve just this workspace's switches before handing them to Pi.
  Map<String, dynamic> skillSwitches(String? workspaceId) {
    String? visible(String key) {
      if (isSkillKey(key)) return key;
      if (workspaceId == null || !key.startsWith('workspace/$workspaceId/')) {
        return null;
      }
      return 'workspace/${key.split('/').last}';
    }

    return {
      'disabled': disabledSkills.map(visible).whereType<String>().toList(),
      'modes': {
        for (final entry in skillModes.entries)
          if (visible(entry.key) case final String key) key: entry.value,
      },
    };
  }

  static double _panelWidth(Map<String, dynamic> value) {
    final stored = (value['panelWidth'] as num?)?.toDouble();
    var width = stored != null && stored.isFinite ? stored : 520.0;
    // One-time migration to the wider layout; subsequent user sizes survive.
    if ((value['panelLayoutVersion'] as num? ?? 0) < 1 && width < 520) {
      width = 520;
    }
    return width.clamp(320.0, 1280.0);
  }
}

class AgentWorkspace {
  const AgentWorkspace({
    required this.id,
    required this.name,
    required this.directory,
    required this.createdAt,
    this.customSystemPrompt,
    this.customSystemPromptPrefix,
    this.lastSessionId,
  });
  final String id, name;
  final Directory directory;
  final DateTime createdAt;
  final String? customSystemPrompt, customSystemPromptPrefix, lastSessionId;
  Directory get sessions => Directory(p.join(agentDirectory.path, 'sessions'));
  Directory get agentDirectory => agentWorkspaceData(directory);
  Directory get prompts => Directory(p.join(agentDirectory.path, 'prompts'));
  Directory get skills => Directory(p.join(agentDirectory.path, 'skills'));
  Map<String, dynamic> toJson() => {
    'schema': 2,
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'customSystemPrompt': customSystemPrompt,
    if (customSystemPromptPrefix != null)
      'customSystemPromptPrefix': customSystemPromptPrefix,
    'lastSessionId': lastSessionId,
  };
}

class AgentAttachment {
  const AgentAttachment({
    required this.id,
    required this.name,
    required this.relativePath,
    required this.mimeType,
    required this.bytes,
    required this.sha256Hex,
    this.width,
    this.height,
    this.metadata,
  });
  final String id, name, relativePath, mimeType, sha256Hex;
  final int bytes;
  final int? width, height;
  final Map<String, dynamic>? metadata;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': relativePath,
    'mimeType': mimeType,
    'bytes': bytes,
    'sha256': sha256Hex,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    if (metadata != null) 'metadata': metadata,
  };
  factory AgentAttachment.fromJson(Map<String, dynamic> value) =>
      AgentAttachment(
        id: value['id'] as String,
        name: value['name'] as String,
        relativePath: agentWorkspaceReference(value['path'] as String),
        mimeType: value['mimeType'] as String,
        bytes: value['bytes'] as int,
        sha256Hex: value['sha256'] as String,
        width: value['width'] as int?,
        height: value['height'] as int?,
        metadata: value['metadata'] is Map
            ? Map<String, dynamic>.from(value['metadata'] as Map)
            : null,
      );
}

class AgentChat {
  const AgentChat({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.createdAt,
    this.lastActivityAt,
    this.sessionFile,
    this.isDraft = false,
    this.systemPromptPrefix = '',
    this.externalClient,
  });
  final bool isDraft;
  final String id, workspaceId, title;
  final String systemPromptPrefix;
  final String? externalClient;
  bool get isExternal => externalClient != null;
  final DateTime createdAt;
  final DateTime? lastActivityAt;
  DateTime get activityAt => lastActivityAt ?? createdAt;

  /// A reference to official Pi history, never copied conversation messages.
  final String? sessionFile;
  AgentChat copyWith({
    String? title,
    String? sessionFile,
    DateTime? lastActivityAt,
    String? systemPromptPrefix,
    bool? isDraft,
  }) => AgentChat(
    id: id,
    workspaceId: workspaceId,
    title: title ?? this.title,
    createdAt: createdAt,
    lastActivityAt: lastActivityAt ?? this.lastActivityAt,
    sessionFile: sessionFile ?? this.sessionFile,
    systemPromptPrefix: systemPromptPrefix ?? this.systemPromptPrefix,
    externalClient: externalClient,
    isDraft: isDraft ?? this.isDraft,
  );

  Map<String, dynamic> toJson() => {
    'schema': 1,
    'id': id,
    'workspaceId': workspaceId,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'lastActivityAt': lastActivityAt?.toIso8601String(),
    'sessionFile': sessionFile,
    'systemPromptPrefix': systemPromptPrefix,
    if (externalClient != null) 'externalClient': externalClient,
  };
}

/// A recoverable deletion. [files] are relative to the workspace (chat) or
/// the trash entry (workspace, stored as `workspace/`).
class AgentTrashEntry {
  const AgentTrashEntry({
    required this.id,
    required this.kind,
    required this.workspaceId,
    required this.title,
    required this.files,
    required this.trashedAt,
    this.chatId,
    this.isDraft = false,
  });
  final String id, kind, workspaceId, title;
  final String? chatId;
  final bool isDraft;
  final List<String> files;
  final DateTime trashedAt;
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'isDraft': isDraft,
    'workspaceId': workspaceId,
    'chatId': chatId,
    'title': title,
    'files': files,
    'trashedAt': trashedAt.toIso8601String(),
  };
}

enum AgentTrashKind { chat, workspace, skill }

/// One row of the Agent "archive" (trash) view.
class AgentTrashItem {
  const AgentTrashItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.trashedAt,
    required this.bytes,
    this.workspace,
  });
  final String id, title;
  final AgentTrashKind kind;
  final DateTime trashedAt;
  final int bytes;

  /// Chat: owning workspace name (null when that workspace is gone).
  /// Skill: original source (`global` / `workspace`).
  final String? workspace;
}

class AgentChatSearchHit {
  const AgentChatSearchHit({
    required this.chatId,
    required this.title,
    required this.snippet,
    this.entryId,
  });
  final String chatId, title, snippet;
  final String? entryId;
}

/// UI-only state. Pi JSONL remains the sole conversation history.
class AgentComposerState {
  const AgentComposerState({
    this.text = '',
    this.attachments = const [],
    this.pending = const [],
    this.interrupted = false,
    this.wasRunning = false,
  });
  final String text;
  final List<AgentAttachment> attachments;
  final List<Map<String, dynamic>> pending;
  final bool interrupted, wasRunning;
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'text': text,
    'attachments': attachments.map((a) => a.toJson()).toList(),
    'pending': pending,
    'wasRunning': wasRunning,
    'interrupted': interrupted,
  };
  factory AgentComposerState.fromJson(
    Map<String, dynamic> value, {
    bool recovered = false,
  }) => AgentComposerState(
    text: value['text'] as String? ?? '',
    attachments: [
      for (final a in value['attachments'] as List? ?? [])
        AgentAttachment.fromJson(Map<String, dynamic>.from(a as Map)),
    ],
    pending: [
      for (final message in value['pending'] as List? ?? [])
        Map<String, dynamic>.from(message as Map),
    ],
    interrupted:
        value['interrupted'] == true ||
        (recovered && value['wasRunning'] == true),
    wasRunning: recovered ? false : value['wasRunning'] == true,
  );
}

class AgentSkillExists implements Exception {
  const AgentSkillExists(this.name);
  final String name;
  @override
  String toString() => 'Skill already exists: $name';
}

/// No credentials, secondary chat format, automatic replay or generation state.
class AgentWorkspaceStore {
  AgentWorkspaceStore(
    this.root, {
    Directory? builtinSkillsDirectory,
    Directory? starterSkillsDirectory,
    String Function(AppLanguage)? defaultSystemPromptBuilder,
  }) : builtinSkillsDirectory =
           builtinSkillsDirectory ??
           Directory(p.join(root.parent.path, 'tools', 'nai-agent', 'skills')),
       starterSkillsDirectory =
           starterSkillsDirectory ??
           (builtinSkillsDirectory == null
               ? Directory(
                   p.join(
                     root.parent.path,
                     'tools',
                     'nai-agent',
                     'starter-skills',
                   ),
                 )
               : null),
       _defaultSystemPromptBuilder =
           defaultSystemPromptBuilder ?? naiAgentDefaultSystemPromptFor;
  final Directory root;
  final String Function(AppLanguage) _defaultSystemPromptBuilder;

  /// Read-only skills shipped with the runtime; replaced on each update.
  final Directory builtinSkillsDirectory;

  /// Optional starter skills seeded once into [globalSkillsDirectory] as
  /// editable, removable user skills.
  final Directory? starterSkillsDirectory;

  /// User skills shared by every workspace; kept with agent-data across updates.
  Directory get globalPromptsDirectory =>
      Directory(p.join(root.path, 'prompts'));
  Directory get globalSkillsDirectory => Directory(p.join(root.path, 'skills'));
  Future<void> _tail = Future.value();
  Future<void>? _starterSkillsEnsured;
  // The workspace store lives for one app session. Always start with a closed dock.
  bool _panelExpanded = false;
  static final _ids = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,100}$');

  Future<T> _write<T>(Future<T> Function() action) {
    final task = _tail.then((_) => action());
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return task;
  }

  static void _id(String id) {
    if (!_ids.hasMatch(id)) {
      throw const FormatException('Invalid Agent identity');
    }
  }

  Directory workspaceDirectory(String id) {
    _id(id);
    return Directory(p.join(root.path, 'workspaces', id));
  }

  Directory _workspaceDataDirectory(String id) =>
      agentWorkspaceData(workspaceDirectory(id));

  File _metadata(String id) =>
      File(p.join(_workspaceDataDirectory(id).path, 'workspace.json'));

  final _layoutMigrations = <String, Future<void>>{};
  Future<void> _ensureWorkspaceLayout(String id) =>
      _layoutMigrations.putIfAbsent(id, () async {
        try {
          await _migrateWorkspaceLayout(id);
          await _retireWorkspaceRules(id);
        } finally {
          _layoutMigrations.remove(id);
        }
      });

  Future<void> _migrateWorkspaceLayout(String id) async {
    final workspace = workspaceDirectory(id);
    final data = _workspaceDataDirectory(id);
    final backup = Directory(p.join(data.path, 'migration-backup'));
    final manifest = File(p.join(backup.path, 'manifest.json'));
    await _guard(data.path);
    await _guard(manifest.path);
    if (await _metadata(id).exists()) {
      if (!await manifest.exists()) return;
      final state = await _read(manifest);
      if (state['complete'] == true) return;
      // Metadata is transferred last; its arrival commits the new layout.
      for (final name in ['.agent', '.pi']) {
        final old = Directory(p.join(workspace.path, name));
        await _guard(old.path);
        if (await old.exists() && await old.list().isEmpty) await old.delete();
      }
      await _atomic(manifest, {...state, 'complete': true});
      return;
    }
    final moves = <({String from, String to})>[];
    Map<String, dynamic> state;
    if (await manifest.exists()) {
      state = await _read(manifest);
      if (state['schema'] != 1 || state['workspaceId'] != id) {
        throw const FormatException('Invalid workspace migration');
      }
      for (final raw in state['moves'] as List) {
        final relative = (raw as Map)['from'] as String;
        final parts = p.split(relative);
        if (p.isAbsolute(relative) ||
            p.normalize(relative) != relative ||
            parts.contains('..') ||
            !(agentWorkspaceManagedNames.contains(relative) ||
                (parts.length == 2 && parts.first == '.agent') ||
                relative == p.join('.pi', 'prompts'))) {
          throw const FormatException('Invalid workspace migration path');
        }
        moves.add((from: relative, to: agentWorkspaceReference(relative)));
      }
      // Recover an interrupted transfer before retrying. Never merge over a
      // project file or overwrite a destination that appeared meanwhile.
      final restore = <({String from, String to})>[];
      for (final move in moves) {
        final from = p.join(workspace.path, move.from);
        final to = p.join(workspace.path, move.to);
        await _guardTree(from);
        await _guardTree(to);
        if (await FileSystemEntity.type(from) ==
                FileSystemEntityType.notFound &&
            await FileSystemEntity.type(to) != FileSystemEntityType.notFound) {
          restore.add((from: to, to: from));
        }
      }
      await _transfer(restore);
    } else {
      final legacy = File(p.join(workspace.path, 'workspace.json'));
      await _guard(legacy.path);
      if (!await legacy.exists()) return;
      if ((await _read(legacy))['id'] != id) {
        throw const FormatException('Workspace identity differs');
      }
      for (final name in agentWorkspaceManagedNames.where(
        (n) => n != 'workspace.json',
      )) {
        if (await FileSystemEntity.type(
              p.join(workspace.path, name),
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
          moves.add((from: name, to: agentWorkspaceReference(name)));
        }
      }
      final oldAgent = Directory(p.join(workspace.path, '.agent'));
      await _guardTree(oldAgent.path);
      if (await oldAgent.exists()) {
        await for (final entry in oldAgent.list(followLinks: false)) {
          final relative = p.join('.agent', p.basename(entry.path));
          moves.add((from: relative, to: agentWorkspaceReference(relative)));
        }
      }
      final prompts = p.join('.pi', 'prompts');
      if (await FileSystemEntity.type(
            p.join(workspace.path, prompts),
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound) {
        moves.add((from: prompts, to: agentWorkspaceReference(prompts)));
      }
      moves.add((
        from: 'workspace.json',
        to: agentWorkspaceReference('workspace.json'),
      ));
      state = {
        'schema': 1,
        'workspaceId': id,
        'complete': false,
        'moves': [
          for (final move in moves) {'from': move.from},
        ],
      };
    }
    if (moves.isEmpty ||
        moves.last.from != 'workspace.json' ||
        moves.map((move) => move.to).toSet().length != moves.length) {
      throw const FormatException('Conflicting workspace migration paths');
    }
    for (final move in moves) {
      await _guardTree(p.join(workspace.path, move.from));
      final target = p.join(workspace.path, move.to);
      await _guard(target);
      if (await FileSystemEntity.type(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Workspace migration destination already exists');
      }
    }
    await _atomic(manifest, state);
    final hashes = <String, String>{};
    for (final move in moves) {
      final source = p.join(workspace.path, move.from);
      final entries =
          await FileSystemEntity.type(source) == FileSystemEntityType.directory
          ? await Directory(
              source,
            ).list(recursive: true, followLinks: false).toList()
          : <FileSystemEntity>[File(source)];
      await Directory(
        p.join(backup.path, move.from),
      ).parent.create(recursive: true);
      if (await FileSystemEntity.type(source) ==
          FileSystemEntityType.directory) {
        await Directory(p.join(backup.path, move.from)).create(recursive: true);
      }
      for (final entry in entries) {
        final relative = p.relative(entry.path, from: workspace.path);
        final target = p.join(backup.path, relative);
        await _guard(target);
        if (entry is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entry is File) {
          await File(target).parent.create(recursive: true);
          await entry.copy(target);
          final digest = await sha256.bind(entry.openRead()).first;
          if (digest != await sha256.bind(File(target).openRead()).first) {
            throw StateError('Workspace changed while backing up');
          }
          hashes[relative] = digest.toString();
        }
      }
    }
    await _atomic(manifest, {...state, 'sha256': hashes});
    for (final entry in hashes.entries) {
      if ((await sha256
                  .bind(File(p.join(workspace.path, entry.key)).openRead())
                  .first)
              .toString() !=
          entry.value) {
        throw StateError('Workspace changed before migration');
      }
    }
    await _transfer([
      for (final move in moves)
        (
          from: p.join(workspace.path, move.from),
          to: p.join(workspace.path, move.to),
        ),
    ]);
    for (final name in ['.agent', '.pi']) {
      final old = Directory(p.join(workspace.path, name));
      await _guard(old.path);
      if (await old.exists() && await old.list().isEmpty) await old.delete();
    }
    await _atomic(manifest, {...state, 'sha256': hashes, 'complete': true});
  }

  /// Retire the old supplementary-rule layer once, preserving its contents in
  /// the project's single rules file and keeping the original contents in history.
  Future<void> _retireWorkspaceRules(String id) async {
    final metadata = await _read(_metadata(id));
    if (metadata['id'] != id || metadata['schema'] == 2) return;
    final workspace = workspaceDirectory(id);
    final project = File(p.join(workspace.path, 'AGENTS.md'));
    await _guard(project.path);
    final oldRules = <File, String>{};
    for (final path in [
      p.join(_workspaceDataDirectory(id).path, 'instructions.md'),
      p.join(workspace.path, 'instructions.md'),
    ]) {
      await _guard(path);
      final file = File(path);
      if (await file.exists()) oldRules[file] = await file.readAsString();
    }
    if (oldRules.isNotEmpty) {
      final original = await project.exists()
          ? await project.readAsString()
          : null;
      var combined = original ?? '';
      for (final text in oldRules.values) {
        final rule = text.trim();
        if (rule.isNotEmpty && !combined.contains(rule)) {
          combined = combined.trimRight().isEmpty
              ? rule
              : '${combined.trimRight()}\n\n$rule';
        }
      }
      await _atomic(
        File(
          p.join(
            _workspaceDataDirectory(id).path,
            'prompt-history',
            '${const Uuid().v4()}-retired-rules.json',
          ),
        ),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'projectRules': original,
          'retiredFiles': {
            for (final entry in oldRules.entries)
              p.relative(entry.key.path, from: workspace.path): entry.value,
          },
        },
      );
      final current = await project.exists()
          ? await project.readAsString()
          : null;
      if (current != original) {
        throw StateError('Project rules changed while migrating');
      }
      if (combined != (original ?? '')) await _atomicText(project, combined);
      for (final entry in oldRules.entries) {
        if (await entry.key.readAsString() != entry.value) {
          throw StateError('Supplementary rules changed while migrating');
        }
        await entry.key.delete();
      }
    }
    await _atomic(_metadata(id), {...metadata, 'schema': 2});
  }

  Future<void> _atomic(File file, Map<String, dynamic> value) =>
      _atomicText(file, const JsonEncoder.withIndent('  ').convert(value));

  Future<void> _atomicText(File file, String text) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.${const Uuid().v4()}.tmp');
    try {
      await temporary.writeAsString(text, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<Map<String, dynamic>> _read(File file) async {
    if (!await file.exists()) return {};
    final value = jsonDecode(await file.readAsString());
    if (value is! Map) throw const FormatException('Invalid Agent state');
    return Map<String, dynamic>.from(value);
  }

  /// Permission choices for panel-only sessions are separate from global
  /// settings. An imported story id is never used as a path component.
  AgentWorkspaceStore panelScope(String role, String id) => AgentWorkspaceStore(
    Directory(
      p.join(
        root.path,
        'panel-permissions',
        sha256.convert(utf8.encode('$role/$id')).toString(),
      ),
    ),
  );

  Future<AgentSettings> readSettings() async {
    final current = AgentSettings.fromJson({
      ...await _read(File(p.join(root.path, 'settings.json'))),
      'panelExpanded': _panelExpanded,
    });
    // Legacy workspace/name switches applied to every existing workspace.
    // Expand them in memory, including restorable workspaces. Only a normal
    // settings write persists the migration, never an inventory read.
    bool legacy(String key) =>
        AgentSettings.isSkillKey(key) && AgentSettings._localSkill(key);
    if (!current.disabledSkills.any(legacy) &&
        !current.skillModes.keys.any(legacy)) {
      return current;
    }
    final ids = <String>{};
    for (final archived in [false, true]) {
      final parent = Directory(
        p.join(archived ? p.join(root.path, 'trash') : root.path, 'workspaces'),
      );
      if (!await parent.exists()) continue;
      await for (final entry in parent.list(followLinks: false)) {
        if (entry is! Directory) continue;
        final name = p.basename(entry.path);
        final id = archived ? name.replaceFirst(RegExp(r'^\d+-'), '') : name;
        if (_ids.hasMatch(id)) ids.add(id);
      }
    }
    if (ids.isEmpty) return current;
    Iterable<String> expand(String key) => legacy(key)
        ? ids.map((id) => AgentSettings._storedKey(key, id))
        : [key];
    return AgentSettings.fromJson({
      ...current.toJson(),
      'disabledSkills': current.disabledSkills.expand(expand).toList(),
      'skillModes': {
        for (final entry in current.skillModes.entries)
          for (final key in expand(entry.key)) key: entry.value,
      },
    });
  }

  Future<void> saveSettings(AgentSettings settings) => _write(() async {
    await _saveSettings(settings);
  });
  Future<AgentSettings> patchSettings(Map<String, dynamic> changes) =>
      patchSettingsChecked(changes);

  Future<AgentSettings> patchSettingsChecked(
    Map<String, dynamic> changes, {
    Map<String, dynamic>? expected,
  }) => _write(() async {
    final current = await readSettings();
    if (expected != null) {
      final values = current.toJson();
      for (final entry in expected.entries) {
        if (!const DeepCollectionEquality().equals(
          values[entry.key],
          entry.value,
        )) {
          throw StateError('Agent settings changed while editing');
        }
      }
    }
    final settings = AgentSettings.fromJson({
      ...current.toJson(),
      ...changes,
      'reasoningEfforts': {
        ...current.reasoningEfforts,
        ...?changes['reasoningEfforts'] as Map?,
      },
    });
    await _saveSettings(settings);
    return settings;
  });

  /// Mutate only one explicit user-selected extension against the latest settings.
  Future<AgentSettings> configureExtension(
    String path, {
    bool? enabled,
    bool remove = false,
  }) => _write(() async {
    if (!p.isAbsolute(path)) {
      throw const FormatException('Extension path must be absolute');
    }
    final current = await readSettings();
    final key = p.normalize(path);
    bool matches(AgentExtensionConfig value) => Platform.isWindows
        ? p.normalize(value.path).toLowerCase() == key.toLowerCase()
        : p.normalize(value.path) == key;
    final existing = current.extensions.where(matches).firstOrNull;
    if (existing == null && !remove) {
      final type = await FileSystemEntity.type(path);
      if (type != FileSystemEntityType.directory &&
          (type != FileSystemEntityType.file ||
              !{
                '.ts',
                '.js',
                '.mjs',
                '.cjs',
              }.contains(p.extension(path).toLowerCase()))) {
        throw const FormatException('Select a Pi extension file or directory');
      }
      if (current.extensions.length >= 64) {
        throw const FormatException('Too many extensions');
      }
    }
    final extensions = [
      for (final value in current.extensions)
        if (!matches(value))
          value
        else if (!remove)
          AgentExtensionConfig(
            path: value.path,
            enabled: enabled ?? value.enabled,
          ),
      if (existing == null && !remove)
        AgentExtensionConfig(path: key, enabled: enabled ?? true),
    ];
    final result = AgentSettings.fromJson({
      ...current.toJson(),
      'extensions': extensions.map((value) => value.toJson()).toList(),
    });
    await _saveSettings(result);
    return result;
  });
  Future<void> _saveSettings(AgentSettings settings) async {
    final file = File(p.join(root.path, 'settings.json'));
    final old = await _read(file);
    if (old.isNotEmpty &&
        (old['customSystemPrompt'] != settings.customSystemPrompt ||
            (old['globalInstructions'] ?? '') != settings.globalInstructions ||
            (old['systemPromptPrefix'] ?? '') != settings.systemPromptPrefix)) {
      await _atomic(
        File(p.join(root.path, 'prompt-history', '${const Uuid().v4()}.json')),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'promptVersion': old['promptVersion'],
          'customSystemPrompt': old['customSystemPrompt'],
          'globalInstructions': old['globalInstructions'] ?? '',
          'systemPromptPrefix': old['systemPromptPrefix'] ?? '',
        },
      );
    }
    await _atomic(file, settings.toJson()..remove('panelExpanded'));
    _panelExpanded = settings.panelExpanded;
  }

  Future<AgentWorkspace> createWorkspace(String name) =>
      _write(() => _createWorkspace(const Uuid().v4(), name));

  /// Created on the first global task, independently of the selected image chat.
  Future<AgentWorkspace> studioWorkspace() => _write(() async {
    final id = studioTarget.id;
    if (await _metadata(id).exists()) return getWorkspace(id);
    return _createWorkspace(id, 'W.O.F Studio');
  });

  Future<AgentWorkspace> _createWorkspace(String id, String name) async {
    if (name.trim().isEmpty) {
      throw const FormatException('Workspace name is empty');
    }
    // One stable ID governs the path; display names are never paths.
    final actual = AgentWorkspace(
      id: id,
      name: name.trim(),
      directory: workspaceDirectory(id),
      createdAt: DateTime.now(),
    );
    for (final child in [
      'notes',
      'outputs',
      'attachments',
      'sessions',
      'snapshots',
      'skills',
      'prompts',
      'ui',
    ]) {
      await Directory(
        p.join(actual.agentDirectory.path, child),
      ).create(recursive: true);
    }
    await _atomic(_metadata(actual.id), actual.toJson());
    return actual;
  }

  Future<AgentWorkspace> getWorkspace(String id) async {
    await _ensureWorkspaceLayout(id);
    final value = await _read(_metadata(id));
    if (value['id'] != id) {
      throw const FormatException('Workspace is missing or identity differs');
    }
    final directory = workspaceDirectory(id);
    final resolved = await directory.resolveSymbolicLinks();
    final parent = await Directory(
      p.join(root.path, 'workspaces'),
    ).resolveSymbolicLinks();
    if (!p.isWithin(parent, resolved)) {
      throw const FormatException('Workspace directory leaves Agent data');
    }
    return AgentWorkspace(
      id: id,
      name: value['name'] as String,
      directory: directory,
      createdAt: DateTime.parse(value['createdAt'] as String),
      customSystemPrompt: value['customSystemPrompt'] as String?,
      customSystemPromptPrefix: value['customSystemPromptPrefix'] as String?,
      lastSessionId: value['lastSessionId'] as String?,
    );
  }

  Future<List<AgentWorkspace>> listWorkspaces() async {
    final parent = Directory(p.join(root.path, 'workspaces'));
    if (!await parent.exists()) return [];
    final result = <AgentWorkspace>[];
    await for (final item in parent.list(followLinks: false)) {
      if (item is Directory && _ids.hasMatch(p.basename(item.path))) {
        result.add(await getWorkspace(p.basename(item.path)));
      }
    }
    result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }

  Future<AgentWorkspace> updateWorkspace(
    String id, {
    String? name,
    String? customSystemPrompt,
    bool resetPrompt = false,
    String? customSystemPromptPrefix,
    bool resetPrefix = false,
    String? lastSessionId,
    bool clearLastSessionId = false,
    bool checkPrompt = false,
    String? expectedPrompt,
    bool checkPrefix = false,
    String? expectedPrefix,
    bool requireSelected = false,
  }) => _write(() async {
    final old = await getWorkspace(id);
    if (checkPrompt && old.customSystemPrompt != expectedPrompt) {
      throw StateError('Workspace prompt changed while editing');
    }
    if (checkPrefix && old.customSystemPromptPrefix != expectedPrefix) {
      throw StateError('Workspace prefix changed while editing');
    }
    if (requireSelected && (await readSettings()).selectedWorkspaceId != id) {
      throw StateError('Selected workspace changed while editing');
    }
    if (name != null && name.trim().isEmpty) {
      throw const FormatException('Workspace name is empty');
    }
    if (lastSessionId != null) _id(lastSessionId);
    final value = AgentWorkspace(
      id: id,
      name: name?.trim() ?? old.name,
      directory: old.directory,
      createdAt: old.createdAt,
      customSystemPrompt: resetPrompt
          ? null
          : customSystemPrompt ?? old.customSystemPrompt,
      customSystemPromptPrefix:
          resetPrefix || customSystemPromptPrefix?.trim().isEmpty == true
          ? null
          : customSystemPromptPrefix ?? old.customSystemPromptPrefix,
      lastSessionId: clearLastSessionId
          ? null
          : lastSessionId ?? old.lastSessionId,
    );
    if (value.customSystemPrompt != old.customSystemPrompt ||
        value.customSystemPromptPrefix != old.customSystemPromptPrefix) {
      await _atomic(
        File(
          p.join(
            old.agentDirectory.path,
            'prompt-history',
            '${const Uuid().v4()}.json',
          ),
        ),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'customSystemPrompt': old.customSystemPrompt,
          'customSystemPromptPrefix': old.customSystemPromptPrefix,
        },
      );
    }
    await _atomic(_metadata(id), value.toJson());
    return value;
  });
  Future<String> effectiveSystemPrompt(
    String workspaceId, {
    String chatPrefix = '',
    bool forHost = false,
    Set<String>? automaticSkills,
  }) async {
    final workspace = await getWorkspace(workspaceId);
    final settings = await readSettings();
    final projectFile = File(p.join(workspace.directory.path, 'AGENTS.md'));
    final projectRules = await projectFile.exists()
        ? await projectFile.readAsString()
        : '';
    final zh = currentAppLanguage.isChinese;
    final prefix =
        workspace.customSystemPromptPrefix ?? settings.systemPromptPrefix;
    final custom = workspace.customSystemPrompt ?? settings.customSystemPrompt;
    var base = custom ?? _defaultSystemPromptBuilder(currentAppLanguage);
    // Only the built-in image base delegates routing to Pi. Its actual tool
    // exposure and winning skills are known after package resolution there.
    if (custom == null &&
        base == naiAgentDefaultSystemPromptFor(currentAppLanguage)) {
      final route = base
          .split('\n')
          .singleWhere((line) => line.contains('mcp__nai_studio'));
      if (forHost) {
        base = base.replaceFirst(
          route,
          '<!--wof-studio-route:${zh ? "zh" : "en"}-->',
        );
      } else if (automaticSkills != null) {
        final available =
            settings.studioMcpEnabled && settings.studioMcpExposure != 'hidden';
        var preview = route;
        if (!available) {
          preview = zh
              ? '用 studio_context 查看草稿和参数。Studio 业务工具不可用，不要用文件或命令绕过。'
              : 'Inspect drafts and parameters with studio_context. Studio business tools are unavailable. Do not bypass them with files or commands.';
        } else {
          if (!automaticSkills.contains('nai-studio')) {
            preview = preview.replaceFirst(
              zh ? '，详见 nai-studio skill' : ' (see the nai-studio skill)',
              '',
            );
          }
          if (settings.studioMcpExposure != 'codemode') {
            final direct = settings.studioMcpExposure == 'direct';
            preview = preview.replaceFirst(
              zh ? '默认通过 codemode 调用' : 'By default use codemode with',
              zh
                  ? (direct ? '直接调用' : '先用 tool_search 查找再调用')
                  : (direct ? 'Call' : 'Use tool_search to discover'),
            );
          }
        }
        if (!automaticSkills.contains('nai-prompt')) {
          preview = preview.replaceFirst(
            zh
                ? '，写或改提示词前读 nai-prompt skill'
                : ' Read the nai-prompt skill before writing or editing prompts.',
            '',
          );
        } else if (!available) {
          preview += zh
              ? '写或改提示词前读 nai-prompt skill。'
              : ' Read the nai-prompt skill before writing or editing prompts.';
        }
        base = base.replaceFirst(route, preview);
      }
    }
    return [
      if (prefix.trim().isNotEmpty) prefix,
      if (chatPrefix.trim().isNotEmpty) chatPrefix,
      base,
      if (settings.globalInstructions.trim().isNotEmpty)
        '${zh ? '用户的全局指令：' : 'User global instructions:'}\n'
            '${settings.globalInstructions}',
      if (projectRules.trim().isNotEmpty)
        'Project instructions (AGENTS.md):\n$projectRules',
      zh
          ? '启动器工作区资料在 .W.O.F/；笔记在 .W.O.F/notes/，默认产物在 .W.O.F/outputs/。项目文件按用户指定的路径组织。'
          : 'Launcher workspace data lives in .W.O.F/; notes in .W.O.F/notes/ and default outputs in .W.O.F/outputs/. Organize project files at the paths requested by the user.',
    ].join('\n\n');
  }

  /// Host-side skill sources and switches. Pi formats the catalog itself.
  Map<String, dynamic> packageConfig(
    AgentWorkspace? workspace,
    AgentSettings settings,
  ) => {
    'globalDirectory': root.absolute.path,
    'entries': [
      for (final item in settings.packages)
        if (item.workspaceId == null || item.workspaceId == workspace?.id)
          {
            'source': item.source,
            'enabled': item.enabled,
            'scope': item.workspaceId == null ? 'global' : 'workspace',
          },
    ],
  };

  Map<String, dynamic> skillConfig(
    AgentWorkspace workspace,
    AgentSettings settings,
  ) {
    return {
      'builtinDirectory': builtinSkillsDirectory.absolute.path,
      'globalDirectory': globalSkillsDirectory.absolute.path,
      'workspaceDirectory': workspace.skills.absolute.path,
      ...settings.skillSwitches(workspace.id),
      'cwd': workspace.directory.absolute.path,
      'agentDir': workspace.agentDirectory.absolute.path,
      'packages': packageConfig(workspace, settings),
    };
  }

  Directory skillSourceDirectory(String source, {String? workspaceId}) =>
      switch (source) {
        'builtin' => builtinSkillsDirectory,
        'global' => globalSkillsDirectory,
        'workspace' => Directory(
          p.join(_workspaceDataDirectory(workspaceId!).path, 'skills'),
        ),
        _ => throw FormatException('Invalid skill source: $source'),
      };

  File get _starterSkillsReceipt =>
      File(p.join(root.path, 'starter-skills.json'));

  /// Seeds bundled starter skills into [globalSkillsDirectory] at most once per
  /// skill name. User edits and deletions persist across restarts and updates.
  Future<void> ensureStarterSkills() {
    final starter = starterSkillsDirectory;
    if (starter == null) return Future.value();
    final pending = _starterSkillsEnsured;
    if (pending != null) return pending;
    final task = _write(() => _ensureStarterSkills(starter)).catchError((
      Object error,
      StackTrace stack,
    ) {
      _starterSkillsEnsured = null;
      Error.throwWithStackTrace(error, stack);
    });
    _starterSkillsEnsured = task;
    return task;
  }

  Future<void> _ensureStarterSkills(Directory starter) async {
    if (!await starter.exists()) return;
    final available = <(String, Directory)>[];
    await for (final entity in starter.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (!naiAgentSkillName.hasMatch(name) || name.length > 64) continue;
      final skillFile = File(p.join(entity.path, 'SKILL.md'));
      if (await FileSystemEntity.type(skillFile.path, followLinks: false) !=
          FileSystemEntityType.file) {
        continue;
      }
      available.add((name, entity));
    }
    if (available.isEmpty) return;
    available.sort((a, b) => a.$1.compareTo(b.$1));

    final receipt = _starterSkillsReceipt;
    await _guard(receipt.path);
    await _guard(globalSkillsDirectory.path);
    Map<String, dynamic> stored = const {};
    try {
      stored = await _read(receipt);
    } on FormatException {
      stored = const {};
    }
    final seeded = <String>{
      for (final item in stored['seeded'] as List? ?? const [])
        if (item is String && naiAgentSkillName.hasMatch(item)) item,
    };
    var changed = false;
    for (final (name, sourceDir) in available) {
      if (seeded.contains(name)) continue;
      final target = Directory(p.join(globalSkillsDirectory.path, name));
      await _guard(target.path);
      if (await FileSystemEntity.type(target.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        await globalSkillsDirectory.create(recursive: true);
        await _copyTree(sourceDir, target);
      }
      seeded.add(name);
      changed = true;
    }
    if (changed) {
      final ordered = seeded.toList()..sort();
      await _atomic(receipt, {'schema': 1, 'seeded': ordered});
    }
  }

  /// Switch one user skill or change its invocation mode against the latest settings.
  Future<AgentSettings> configureSkill(
    String key, {
    String? workspaceId,
    bool? enabled,
    String? mode,
  }) => _write(() async {
    if (!AgentSettings.isSkillKey(key)) {
      throw const FormatException('Invalid skill key');
    }
    if (mode != null && !const {'auto', 'manual'}.contains(mode)) {
      throw const FormatException('Invalid skill mode');
    }
    final storedKey = AgentSettings._storedKey(key, workspaceId);
    final current = await readSettings();
    final result = AgentSettings.fromJson({
      ...current.toJson(),
      if (enabled != null)
        'disabledSkills': [
          for (final value in current.disabledSkills)
            if (value != storedKey) value,
          if (!enabled) storedKey,
        ],
      if (mode != null) 'skillModes': {...current.skillModes, storedKey: mode},
    });
    await _saveSettings(result);
    return result;
  });

  /// Copy a user-selected skill folder (with SKILL.md) into a skill source.
  /// Never overwrites; the original folder is neither linked nor watched.
  Future<String> importSkill(
    String folder, {
    required String source,
    String? workspaceId,
  }) => _write(() async {
    final from = Directory(folder);
    if (!p.isAbsolute(folder) || !await from.exists()) {
      throw const FormatException('Select a skill folder');
    }
    if (!await File(p.join(from.path, 'SKILL.md')).exists()) {
      throw const FormatException('The folder has no SKILL.md');
    }
    final name = p.basename(p.normalize(from.path));
    final target = await _newSkillTarget(source, name, workspaceId);
    await _copyTree(from, target);
    return name;
  });

  /// Create an empty user skill with valid front matter.
  Future<String> createSkill(
    String name, {
    required String source,
    String? workspaceId,
  }) => _write(() async {
    final target = await _newSkillTarget(source, name, workspaceId);
    final temporary = Directory('${target.path}.${const Uuid().v4()}.tmp');
    try {
      await temporary.create(recursive: true);
      await File(p.join(temporary.path, 'SKILL.md')).writeAsString(
        '---\nname: $name\n'
        'description: Describe when the Agent should use this skill.\n'
        '---\n\n# $name\n',
        flush: true,
      );
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
    return name;
  });

  /// Copy a built-in skill to the global folder; the copy then replaces it.
  Future<String> copyBuiltinSkill(String name) => _write(() async {
    if (!naiAgentBuiltinSkillNames.contains(name)) {
      throw const FormatException('Unknown built-in skill');
    }
    final from = Directory(p.join(builtinSkillsDirectory.path, name));
    if (!await from.exists()) {
      throw const FormatException('Built-in skill missing');
    }
    final target = await _newSkillTarget('global', name, null);
    await _copyTree(from, target);
    return name;
  });

  /// Move a user skill folder into `skill-trash/`; nothing is deleted outright.
  Future<AgentSettings> removeSkill(
    String key, {
    String? workspaceId,
  }) => _write(() async {
    if (!AgentSettings.isSkillKey(key) || key.startsWith('builtin/')) {
      throw const FormatException('Only user skills can be removed');
    }
    final storedKey = AgentSettings._storedKey(key, workspaceId);
    final parts = key.split('/');
    final folder = Directory(
      p.join(
        skillSourceDirectory(parts[0], workspaceId: workspaceId).path,
        parts[1],
      ),
    );
    if (await folder.exists()) {
      final trash = Directory(
        p.join(
          root.path,
          'skill-trash',
          '${DateTime.now().millisecondsSinceEpoch}-${parts[0]}-${parts[1]}',
        ),
      );
      await trash.parent.create(recursive: true);
      await folder.rename(trash.path);
    }
    final current = await readSettings();
    final result = AgentSettings.fromJson({
      ...current.toJson(),
      'disabledSkills': [
        for (final value in current.disabledSkills)
          if (value != storedKey) value,
      ],
      'skillModes': {...current.skillModes}..remove(storedKey),
    });
    await _saveSettings(result);
    return result;
  });

  Future<Directory> _newSkillTarget(
    String source,
    String name,
    String? workspaceId,
  ) async {
    if (source != 'global' && source != 'workspace') {
      throw FormatException('Invalid skill source: $source');
    }
    if (!naiAgentSkillName.hasMatch(name) || name.length > 64) {
      throw const FormatException('Invalid skill name');
    }
    final parent = skillSourceDirectory(source, workspaceId: workspaceId);
    final target = Directory(p.join(parent.path, name));
    if (await FileSystemEntity.type(target.path) !=
        FileSystemEntityType.notFound) {
      throw AgentSkillExists(name);
    }
    await parent.create(recursive: true);
    return target;
  }

  static Future<void> _copyTree(Directory from, Directory to) async {
    final temporary = Directory('${to.path}.${const Uuid().v4()}.tmp');
    try {
      await temporary.create(recursive: true);
      await for (final entity in from.list(
        recursive: true,
        followLinks: false,
      )) {
        final relative = p.relative(entity.path, from: from.path);
        if (p
            .split(relative)
            .any((part) => part == '.git' || part == 'node_modules')) {
          continue;
        }
        final target = p.join(temporary.path, relative);
        if (entity is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entity is File) {
          await File(target).parent.create(recursive: true);
          await entity.copy(target);
        }
      }
      await temporary.rename(to.path);
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<AgentChat> createChat(
    String workspaceId,
    String title, {
    String? externalClient,
  }) => _write(() async {
    await getWorkspace(workspaceId);
    final chat = AgentChat(
      id: const Uuid().v4(),
      workspaceId: workspaceId,
      title: title.trim(),
      createdAt: DateTime.now(),
      externalClient: externalClient,
    );
    await _atomic(
      File(
        p.join(
          _workspaceDataDirectory(workspaceId).path,
          'ui',
          'chats',
          '${chat.id}.json',
        ),
      ),
      chat.toJson(),
    );
    return chat;
  });

  /// Materialize an in-memory draft with its existing identity, never overwrite.
  Future<AgentChat> saveDraftChat(AgentChat draft) => _write(() async {
    _id(draft.id);
    final workspace = await getWorkspace(draft.workspaceId);
    final file = File(
      p.join(workspace.agentDirectory.path, 'ui', 'chats', '${draft.id}.json'),
    );
    await _guard(file.path);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Chat already exists');
    }
    final chat = draft.copyWith(isDraft: false);
    await _atomic(file, chat.toJson());
    return chat;
  });

  /// Draft composers stay in memory; only staged attachment files need cleanup.
  Future<void> discardDraftChat(String workspaceId, String chatId) =>
      _write(() async {
        _id(chatId);
        final workspace = await getWorkspace(workspaceId);
        final chatFile = p.join(
          workspace.agentDirectory.path,
          'ui',
          'chats',
          '$chatId.json',
        );
        await _guard(chatFile);
        if (await FileSystemEntity.type(chatFile, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw StateError('Cannot discard a saved chat');
        }
        for (final path in [
          p.join(workspace.agentDirectory.path, 'attachments', chatId),
          _composer(workspaceId, chatId).path,
          p.join(workspace.agentDirectory.path, 'ui', 'receipts', chatId),
        ]) {
          await _guardTree(path);
          await _deleteEntity(path);
        }
      });

  Future<List<AgentChat>> listChats(String workspaceId) async {
    await getWorkspace(workspaceId);
    final data = _workspaceDataDirectory(workspaceId);
    await _guard(data.path);
    await StudioOperations.clean(data);
    final dir = Directory(
      p.join(_workspaceDataDirectory(workspaceId).path, 'ui', 'chats'),
    );
    await _guard(dir.path);
    if (!await dir.exists()) return [];
    final result = <AgentChat>[];
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File || p.extension(file.path) != '.json') continue;
      await _guard(file.path);
      final value = await _read(file);
      final id = value['id'] as String;
      _id(id);
      if (value['workspaceId'] != workspaceId ||
          p.basename(file.path) != '$id.json') {
        throw const FormatException('Chat identity differs');
      }
      result.add(
        AgentChat(
          id: id,
          workspaceId: workspaceId,
          title: value['title'] as String,
          createdAt: DateTime.parse(value['createdAt'] as String),
          lastActivityAt: value['lastActivityAt'] == null
              ? await _legacyChatActivity(
                  workspaceId,
                  value['sessionFile'] as String?,
                )
              : DateTime.parse(value['lastActivityAt'] as String),
          sessionFile: value['sessionFile'] as String?,
          systemPromptPrefix: value['systemPromptPrefix'] as String? ?? '',
          externalClient: value['externalClient'] as String?,
        ),
      );
    }
    result.sort((a, b) {
      final activity = b.activityAt.compareTo(a.activityAt);
      return activity != 0 ? activity : b.createdAt.compareTo(a.createdAt);
    });
    return result;
  }

  Future<AgentChat> updateChat(
    String workspaceId,
    String chatId, {
    String? title,
    String? sessionFile,
    DateTime? lastActivityAt,
    String? systemPromptPrefix,
    String? expectedSystemPromptPrefix,
  }) => _write(() async {
    _id(chatId);
    final chat = (await listChats(
      workspaceId,
    )).where((c) => c.id == chatId).firstOrNull;
    if (chat == null) throw const FormatException('Chat missing');
    if (expectedSystemPromptPrefix != null &&
        chat.systemPromptPrefix != expectedSystemPromptPrefix) {
      throw StateError('Chat instructions changed while editing');
    }
    if (sessionFile != null &&
        (p.isAbsolute(sessionFile) ||
            p.dirname(p.normalize(sessionFile)) != 'sessions' ||
            p.extension(sessionFile) != '.jsonl')) {
      throw const FormatException(
        'Pi session reference leaves workspace sessions',
      );
    }
    final value = chat.copyWith(
      title: title,
      lastActivityAt: lastActivityAt,
      sessionFile: sessionFile,
      systemPromptPrefix: systemPromptPrefix,
    );
    if (value.systemPromptPrefix != chat.systemPromptPrefix) {
      await _atomic(
        File(
          p.join(
            _workspaceDataDirectory(workspaceId).path,
            'prompt-history',
            '${const Uuid().v4()}.json',
          ),
        ),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'chatId': chatId,
          'systemPromptPrefix': chat.systemPromptPrefix,
        },
      );
    }
    await _atomic(
      File(
        p.join(
          _workspaceDataDirectory(workspaceId).path,
          'ui',
          'chats',
          '$chatId.json',
        ),
      ),
      value.toJson(),
    );
    return value;
  });

  // Legacy histories are read once per file version, independently of title or
  // filesystem modification times. No model or session host is started.
  final _legacyActivity = <String, (int, DateTime, DateTime?)>{};
  Future<DateTime?> _legacyChatActivity(
    String workspaceId,
    String? relative,
  ) async {
    if (relative == null) return null;
    final file = File(
      p.join(
        _workspaceDataDirectory(workspaceId).path,
        _sessionRelative(relative),
      ),
    );
    await _guard(file.path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    final cached = _legacyActivity[file.path];
    if (cached != null &&
        cached.$1 == stat.size &&
        cached.$2 == stat.modified) {
      return cached.$3;
    }
    final latest = await Isolate.run(() async {
      DateTime? latest;
      await for (final line
          in file
              .openRead()
              .transform(const Utf8Decoder(allowMalformed: true))
              .transform(const LineSplitter())) {
        dynamic entry;
        try {
          entry = jsonDecode(line);
        } on FormatException {
          continue; // Pi can be appending an unfinished final line.
        }
        if (entry is! Map || entry['type'] != 'message') continue;
        final message = entry['message'];
        if (message is! Map ||
            !const {'user', 'assistant'}.contains(message['role'])) {
          continue;
        }
        final raw = entry['timestamp'];
        final at = raw is String ? DateTime.tryParse(raw) : null;
        if (at != null && (latest == null || at.isAfter(latest))) latest = at;
      }
      return latest;
    });
    _legacyActivity[file.path] = (stat.size, stat.modified, latest);
    return latest;
  }

  /// Reject traversal and links, including links hidden in existing ancestors.
  Future<void> _guard(String path) async {
    final base = p.normalize(p.absolute(root.path));
    final target = p.normalize(p.absolute(path));
    if (target != base && !p.isWithin(base, target)) {
      throw const FormatException('Path leaves Agent data');
    }
    var current = base;
    for (final part in p.split(p.relative(target, from: base))) {
      if (part == '.') continue;
      current = p.join(current, part);
      if (await FileSystemEntity.type(current, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const FormatException(
          'Links are not allowed in Agent storage operations',
        );
      }
    }
  }

  Future<void> _guardTree(String path) async {
    await _guard(path);
    if (await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.directory) {
      await for (final child in Directory(
        path,
      ).list(recursive: true, followLinks: false)) {
        await _guard(child.path);
      }
    }
  }

  static String _sessionRelative(String relative) {
    if (p.isAbsolute(relative) ||
        p.dirname(p.normalize(relative)) != 'sessions' ||
        p.extension(relative) != '.jsonl' ||
        p.split(relative).contains('..')) {
      throw const FormatException(
        'Pi session reference leaves workspace sessions',
      );
    }
    return p.normalize(relative);
  }

  static Future<void> _deleteEntity(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.file) {
      await File(path).delete();
    } else if (type != FileSystemEntityType.notFound) {
      throw const FormatException('Unsupported storage entity');
    }
  }

  Future<void> _move(String from, String to) async {
    final directory =
        await FileSystemEntity.type(from, followLinks: false) ==
        FileSystemEntityType.directory;
    await Directory(p.dirname(to)).create(recursive: true);
    try {
      if (directory) {
        await Directory(from).rename(to);
      } else {
        await File(from).rename(to);
      }
      return;
    } on FileSystemException catch (error) {
      // EXDEV on POSIX; ERROR_NOT_SAME_DEVICE on Windows. Other failures must
      // not become a destructive copy/delete fallback.
      if (!(Platform.isWindows ? const {17} : const {18}).contains(
        error.osError?.errorCode,
      )) {
        rethrow;
      }
    }
    final temporary = '$to.${const Uuid().v4()}.tmp';
    try {
      if (directory) {
        await Directory(temporary).create();
        await for (final child in Directory(
          from,
        ).list(recursive: true, followLinks: false)) {
          final target = p.join(temporary, p.relative(child.path, from: from));
          if (child is Directory) {
            await Directory(target).create(recursive: true);
          } else if (child is File) {
            await File(target).parent.create(recursive: true);
            await child.copy(target);
          } else {
            throw const FormatException('Unsupported storage entity');
          }
        }
        await Directory(temporary).rename(to);
      } else {
        await File(from).copy(temporary);
        await File(temporary).rename(to);
      }
    } finally {
      await _deleteEntity(temporary);
    }
    // Recursive deletion can fail after removing part of a directory. Keep
    // the complete destination on failure; deleting it would lose those files.
    await _deleteEntity(from);
  }

  /// Preflight every destination before moving anything, roll back on I/O error.
  Future<void> _transfer(List<({String from, String to})> moves) async {
    for (final move in moves) {
      await _guardTree(move.from);
      await _guard(move.to);
      if (await FileSystemEntity.type(move.from, followLinks: false) ==
          FileSystemEntityType.notFound) {
        throw StateError('Trash source is missing');
      }
      if (await FileSystemEntity.type(move.to, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Restore destination already exists');
      }
    }
    final done = <({String from, String to})>[];
    try {
      for (final move in moves) {
        await _move(move.from, move.to);
        done.add(move);
      }
    } catch (_) {
      for (final move in done.reversed) {
        await _move(move.to, move.from);
      }
      rethrow;
    }
  }

  Future<void> _trashTransfer(
    AgentTrashEntry entry,
    Directory dir,
    List<({String from, String to})> moves, {
    Map<String, Map<String, dynamic>> extraFiles = const {},
  }) async {
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Trash identity already exists');
    }
    await _atomic(File(p.join(dir.path, 'manifest.json')), entry.toJson());
    try {
      for (final file in extraFiles.entries) {
        await _atomic(File(p.join(dir.path, file.key)), file.value);
      }
      await _transfer(moves);
    } catch (_) {
      // _transfer normally rolls back. Retain the manifest if rollback itself
      // failed and some payload is still in trash, rather than lose user data.
      if (await dir
          .list(followLinks: false)
          .every((item) => p.basename(item.path) == 'manifest.json')) {
        await dir.delete(recursive: true);
      }
      rethrow;
    }
  }

  Directory _trashDirectory(String kind, String id) {
    if (!const {'chats', 'workspaces'}.contains(kind) ||
        !RegExp(r'^\d+-[a-zA-Z0-9][a-zA-Z0-9_-]{0,100}$').hasMatch(id)) {
      throw const FormatException('Invalid trash identity');
    }
    return Directory(p.join(root.path, 'trash', kind, id));
  }

  Future<AgentTrashEntry> readTrashEntry(String kind, String trashId) async {
    final dir = _trashDirectory(kind, trashId);
    await _guardTree(dir.path);
    final value = await _read(File(p.join(dir.path, 'manifest.json')));
    final workspaceId = value['workspaceId'] as String;
    _id(workspaceId);
    final chatId = value['chatId'] as String?;
    if (chatId != null) _id(chatId);
    if (value['id'] != trashId ||
        value['kind'] != kind ||
        (kind == 'chats' && chatId == null)) {
      throw const FormatException('Invalid trash manifest');
    }
    final files = List<String>.from(value['files'] as List);
    final allowed = {
      'ui/chats/$chatId.json',
      'ui/$chatId.json',
      'ui/external/$chatId.json',
      'ui/receipts/$chatId',
      'attachments/$chatId',
    };
    for (final file in files) {
      final normalized = p.posix.normalize(file);
      if (file != normalized ||
          file.contains('\\') ||
          p.posix.isAbsolute(file) ||
          normalized.split('/').contains('..')) {
        throw const FormatException('Invalid trash path');
      }
      if (kind == 'workspaces'
          ? file != 'workspace'
          : !allowed.contains(file) && !_isSessionPath(file)) {
        throw const FormatException('Unexpected trash path');
      }
    }
    if (files.toSet().length != files.length ||
        (kind == 'chats' && !files.contains('ui/chats/$chatId.json')) ||
        (kind == 'workspaces' &&
            (files.length != 1 || files.single != 'workspace'))) {
      throw const FormatException('Invalid trash file list');
    }
    return AgentTrashEntry(
      id: trashId,
      kind: kind,
      workspaceId: workspaceId,
      chatId: chatId,
      isDraft: value['isDraft'] == true,
      title: value['title'] as String,
      files: List.unmodifiable(files),
      trashedAt: DateTime.parse(value['trashedAt'] as String),
    );
  }

  static bool _isSessionPath(String path) {
    try {
      _sessionRelative(path);
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<AgentTrashEntry> trashChat(String workspaceId, String chatId) =>
      _write(() async {
        _id(chatId);
        final workspace = await getWorkspace(workspaceId);
        final chat = (await listChats(
          workspaceId,
        )).firstWhere((chat) => chat.id == chatId);
        final files = <String>[];
        for (final relative in [
          'ui/chats/$chatId.json',
          'ui/$chatId.json',
          'ui/external/$chatId.json',
          'ui/receipts/$chatId',
          if (chat.sessionFile != null)
            _sessionRelative(chat.sessionFile!).replaceAll('\\', '/'),
          'attachments/$chatId',
        ]) {
          final path = p.join(workspace.agentDirectory.path, relative);
          await _guardTree(path);
          if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.notFound) {
            files.add(relative);
          }
        }
        final now = DateTime.now();
        final entry = AgentTrashEntry(
          id: '${now.microsecondsSinceEpoch}-$chatId',
          kind: 'chats',
          workspaceId: workspaceId,
          chatId: chatId,
          title: chat.title,
          files: List.unmodifiable(files),
          trashedAt: now,
        );
        final dir = _trashDirectory(entry.kind, entry.id);
        await _guard(dir.path);
        await _trashTransfer(entry, dir, [
          for (final file in files)
            (
              from: p.join(workspace.agentDirectory.path, file),
              to: p.join(dir.path, file),
            ),
        ]);
        return entry;
      });

  /// Explicitly deleted drafts live only in trash, never in ui/chats before send.
  Future<AgentTrashEntry> trashDraftChat(
    AgentChat chat,
    AgentComposerState composer,
  ) => _write(() async {
    if (!chat.isDraft) throw StateError('Not a draft');
    _id(chat.id);
    final workspace = await getWorkspace(chat.workspaceId);
    final chatPath = p.join(
      workspace.agentDirectory.path,
      'ui',
      'chats',
      '${chat.id}.json',
    );
    await _guard(chatPath);
    if (await FileSystemEntity.type(chatPath, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Draft was already saved');
    }
    final attachment = 'attachments/${chat.id}';
    final from = p.join(workspace.agentDirectory.path, attachment);
    await _guardTree(from);
    final hasAttachments = await Directory(from).exists();
    final now = DateTime.now();
    final entry = AgentTrashEntry(
      id: '${now.microsecondsSinceEpoch}-${chat.id}',
      kind: 'chats',
      workspaceId: chat.workspaceId,
      chatId: chat.id,
      title: chat.title,
      files: [
        'ui/chats/${chat.id}.json',
        'ui/${chat.id}.json',
        if (hasAttachments) attachment,
      ],
      trashedAt: now,
      isDraft: true,
    );
    final dir = _trashDirectory(entry.kind, entry.id);
    await _guard(dir.path);
    await _trashTransfer(
      entry,
      dir,
      [if (hasAttachments) (from: from, to: p.join(dir.path, attachment))],
      extraFiles: {
        'ui/chats/${chat.id}.json': chat.toJson(),
        'ui/${chat.id}.json': composer.toJson(),
      },
    );
    return entry;
  });

  Future<({AgentChat chat, AgentComposerState composer})> readTrashedDraft(
    String trashId,
  ) async {
    final entry = await readTrashEntry('chats', trashId);
    if (!entry.isDraft) throw StateError('Not a trashed draft');
    final dir = _trashDirectory('chats', trashId);
    final value = await _read(
      File(p.join(dir.path, 'ui', 'chats', '${entry.chatId}.json')),
    );
    if (value['id'] != entry.chatId ||
        value['workspaceId'] != entry.workspaceId ||
        value['sessionFile'] != null) {
      throw const FormatException('Invalid draft identity');
    }
    return (
      chat: AgentChat(
        id: entry.chatId!,
        workspaceId: entry.workspaceId,
        title: value['title'] as String,
        createdAt: DateTime.parse(value['createdAt'] as String),
        isDraft: true,
        systemPromptPrefix: value['systemPromptPrefix'] as String? ?? '',
      ),
      composer: AgentComposerState.fromJson(
        await _read(File(p.join(dir.path, 'ui', '${entry.chatId}.json'))),
      ),
    );
  }

  Future<void> restoreChat(String trashId) => _write(() async {
    final entry = await readTrashEntry('chats', trashId);
    final workspace = await getWorkspace(entry.workspaceId);
    final dir = _trashDirectory(entry.kind, trashId);
    // Draft metadata is restored in memory by the controller, but collisions
    // at any original path still prevent restoring the entry.
    for (final file in entry.files) {
      final target = p.join(workspace.agentDirectory.path, file);
      await _guard(target);
      if (await FileSystemEntity.type(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Restore destination already exists');
      }
    }
    await _transfer([
      for (final file in entry.files)
        if (!entry.isDraft || file.startsWith('attachments/'))
          (
            from: p.join(dir.path, file),
            to: p.join(workspace.agentDirectory.path, file),
          ),
    ]);
    await dir.delete(recursive: true);
  });

  Future<AgentTrashEntry> trashWorkspace(String workspaceId) =>
      _write(() async {
        final workspace = await getWorkspace(workspaceId);
        if ((await listWorkspaces()).length <= 1) {
          throw StateError('last_workspace');
        }
        final now = DateTime.now();
        final entry = AgentTrashEntry(
          id: '${now.microsecondsSinceEpoch}-$workspaceId',
          kind: 'workspaces',
          workspaceId: workspaceId,
          title: workspace.name,
          files: const ['workspace'],
          trashedAt: now,
        );
        final dir = _trashDirectory(entry.kind, entry.id);
        await _guardTree(workspace.directory.path);
        await _guard(dir.path);
        await _trashTransfer(entry, dir, [
          (from: workspace.directory.path, to: p.join(dir.path, 'workspace')),
        ]);
        return entry;
      });

  Future<void> restoreWorkspace(String trashId) => _write(() async {
    final entry = await readTrashEntry('workspaces', trashId);
    final dir = _trashDirectory(entry.kind, trashId);
    await _transfer([
      (
        from: p.join(dir.path, 'workspace'),
        to: workspaceDirectory(entry.workspaceId).path,
      ),
    ]);
    await dir.delete(recursive: true);
  });

  /// Every recoverable entry in `trash/` (chats, workspaces) and the older
  /// `skill-trash/` folders, newest first. Corrupt entries are skipped, not
  /// deleted: they stay visible to "empty" and the data folder.
  Future<List<AgentTrashItem>> listTrash() => _write(() async {
    final items = <AgentTrashItem>[];
    for (final kind in const ['chats', 'workspaces']) {
      final dir = Directory(p.join(root.path, 'trash', kind));
      await _guard(dir.path);
      if (!await dir.exists()) continue;
      await for (final child in dir.list(followLinks: false)) {
        if (child is! Directory) continue;
        try {
          final entry = await readTrashEntry(kind, p.basename(child.path));
          final receiptRoot = kind == 'chats'
              ? child
              : agentWorkspaceData(Directory(p.join(child.path, 'workspace')));
          await _guard(receiptRoot.path);
          await StudioOperations.clean(receiptRoot);
          String? workspace;
          if (kind == 'chats') {
            try {
              workspace = (await getWorkspace(entry.workspaceId)).name;
            } catch (_) {
              workspace = null;
            }
          }
          items.add(
            AgentTrashItem(
              id: entry.id,
              kind: kind == 'chats'
                  ? AgentTrashKind.chat
                  : AgentTrashKind.workspace,
              title: entry.title,
              trashedAt: entry.trashedAt,
              bytes: await _treeBytes(child.path),
              workspace: workspace,
            ),
          );
        } catch (_) {
          continue;
        }
      }
    }
    final skills = Directory(p.join(root.path, 'skill-trash'));
    await _guard(skills.path);
    if (await skills.exists()) {
      await for (final child in skills.list(followLinks: false)) {
        if (child is! Directory) continue;
        final match = _skillTrashName.firstMatch(p.basename(child.path));
        if (match == null) continue;
        items.add(
          AgentTrashItem(
            id: p.basename(child.path),
            kind: AgentTrashKind.skill,
            title: match.group(3)!,
            trashedAt: DateTime.fromMillisecondsSinceEpoch(
              int.parse(match.group(1)!),
            ),
            bytes: await _treeBytes(child.path),
            workspace: match.group(2),
          ),
        );
      }
    }
    items.sort((a, b) => b.trashedAt.compareTo(a.trashedAt));
    return items;
  });

  static final _skillTrashName = RegExp(
    r'^(\d+)-(global|workspace)-([a-z0-9]+(?:-[a-z0-9]+)*)$',
  );

  Future<int> _treeBytes(String path) async {
    var bytes = 0;
    await for (final item in Directory(
      path,
    ).list(recursive: true, followLinks: false)) {
      if (item is File) bytes += await item.length();
    }
    return bytes;
  }

  /// Put a removed skill back into the global folder (workspace skills go back
  /// to the global folder too when their workspace is unknown).
  Future<String> restoreSkill(
    String trashId, {
    String? workspaceId,
  }) => _write(() async {
    final match = _skillTrashName.firstMatch(trashId);
    if (match == null) throw const FormatException('Invalid trash identity');
    final from = Directory(p.join(root.path, 'skill-trash', trashId));
    await _guardTree(from.path);
    if (!await from.exists()) throw StateError('Trash entry missing');
    final source = match.group(2) == 'workspace' && workspaceId != null
        ? 'workspace'
        : 'global';
    final target = await _newSkillTarget(source, match.group(3)!, workspaceId);
    await target.parent.create(recursive: true);
    await from.rename(target.path);
    return '$source/${match.group(3)}';
  });

  /// Permanently delete one entry. Irreversible; the UI confirms first.
  Future<void> purgeTrash(AgentTrashKind kind, String id) => _write(() async {
    final String path;
    switch (kind) {
      case AgentTrashKind.chat:
      case AgentTrashKind.workspace:
        path = _trashDirectory(
          kind == AgentTrashKind.chat ? 'chats' : 'workspaces',
          id,
        ).path;
      case AgentTrashKind.skill:
        if (!_skillTrashName.hasMatch(id)) {
          throw const FormatException('Invalid trash identity');
        }
        path = p.join(root.path, 'skill-trash', id);
    }
    await _guardTree(path);
    await _deleteEntity(path);
  });

  Future<void> emptyTrash() => _write(() async {
    for (final name in const ['trash', 'skill-trash']) {
      final path = p.join(root.path, name);
      await _guardTree(path);
      await _deleteEntity(path);
    }
  });

  Future<({int count, int bytes})> trashUsage() => _write(() async {
    final path = p.join(root.path, 'trash');
    await _guardTree(path);
    final dir = Directory(path);
    var count = 0, bytes = 0;
    if (await dir.exists()) {
      await for (final item in dir.list(recursive: true, followLinks: false)) {
        if (item is File) {
          bytes += await item.length();
          if (p.basename(item.path) == 'manifest.json' &&
              p.dirname(p.dirname(p.dirname(item.path))) == path) {
            count++;
          }
        }
      }
    }
    return (count: count, bytes: bytes);
  });

  Future<List<AgentChatSearchHit>> searchChats(
    String workspaceId,
    String query, {
    int limit = 20,
  }) async {
    final workspace = await getWorkspace(workspaceId);
    if (query.trim().isEmpty || limit <= 0) return [];
    final pattern = RegExp(
      RegExp.escape(query.trim()),
      caseSensitive: false,
      unicode: true,
    );
    final candidates = <({AgentChat chat, File file, DateTime modified})>[];
    for (final chat in await listChats(workspaceId)) {
      if (chat.sessionFile == null) continue;
      try {
        final file = File(
          p.join(
            workspace.agentDirectory.path,
            _sessionRelative(chat.sessionFile!),
          ),
        );
        await _guard(file.path);
        final stat = await file.stat();
        if (stat.type == FileSystemEntityType.file) {
          candidates.add((chat: chat, file: file, modified: stat.modified));
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    candidates.sort((a, b) => b.modified.compareTo(a.modified));
    final hits = <AgentChatSearchHit>[];
    for (final candidate in candidates) {
      try {
        await for (final line
            in candidate.file
                .openRead()
                .transform(const Utf8Decoder(allowMalformed: true))
                .transform(const LineSplitter())) {
          dynamic entry;
          try {
            entry = jsonDecode(line);
          } on FormatException {
            continue;
          }
          if (entry is! Map || entry['type'] != 'message') continue;
          final message = entry['message'];
          if (message is! Map ||
              !const {'user', 'assistant'}.contains(message['role'])) {
            continue;
          }
          final content = message['content'];
          final raw = content is String
              ? content
              : content is List
              ? [
                  for (final part in content)
                    if (part is Map &&
                        part['type'] == 'text' &&
                        part['text'] is String)
                      part['text'] as String,
                ].join('\n')
              : '';
          // 搜索只匹配界面可见的消息。
          final text = message['role'] == 'user'
              ? visibleAgentUserText(raw)
              : raw;
          final match = pattern.firstMatch(text);
          if (match == null) continue;
          // Bound extra snippet allocations even for very long message lines.
          final from = (match.start - 62).clamp(0, match.start);
          final before = text.substring(from, match.start).runes.toList();
          final after = text
              .substring(
                match.end,
                (match.end + 64).clamp(match.end, text.length),
              )
              .runes
              .take(31)
              .toList();
          final prefix = String.fromCharCodes(
            before.skip((before.length - 30).clamp(0, before.length)),
          );
          final suffix = String.fromCharCodes(after.take(30));
          final snippet =
              '${from > 0 || before.length > 30 ? '…' : ''}'
              '$prefix${match.group(0)}$suffix${after.length > 30 ? '…' : ''}';
          hits.add(
            AgentChatSearchHit(
              chatId: candidate.chat.id,
              title: candidate.chat.title,
              snippet: snippet,
              entryId: entry['id'] is String ? entry['id'] as String : null,
            ),
          );
          break;
        }
      } on FileSystemException {
        continue;
      }
      if (hits.length >= limit) break;
    }
    return hits;
  }

  File _externalChat(String workspaceId, String chatId) {
    _id(chatId);
    return File(
      p.join(
        _workspaceDataDirectory(workspaceId).path,
        'ui',
        'external',
        '$chatId.json',
      ),
    );
  }

  Future<Map<String, dynamic>> readExternalChat(
    String workspaceId,
    String chatId,
  ) async {
    await getWorkspace(workspaceId);
    return _read(_externalChat(workspaceId, chatId));
  }

  Future<void> saveExternalChat(
    String workspaceId,
    String chatId,
    Map<String, dynamic> record,
  ) => _write(() async {
    await getWorkspace(workspaceId);
    await _atomic(_externalChat(workspaceId, chatId), record);
  });

  File _composer(String workspaceId, String sessionId) {
    _id(sessionId);
    return File(
      p.join(
        _workspaceDataDirectory(workspaceId).path,
        'ui',
        '$sessionId.json',
      ),
    );
  }

  Future<AgentComposerState> readComposer(
    String workspaceId,
    String sessionId,
  ) async {
    await getWorkspace(workspaceId);
    return AgentComposerState.fromJson(
      await _read(_composer(workspaceId, sessionId)),
      recovered: true,
    );
  }

  Future<void> saveComposer(
    String workspaceId,
    String sessionId,
    AgentComposerState state,
  ) => _write(() async {
    await getWorkspace(workspaceId);
    await _atomic(_composer(workspaceId, sessionId), state.toJson());
  });
  Future<AgentAttachment> addAttachment(
    String workspaceId,
    String sessionId, {
    required String name,
    required Uint8List bytes,
    required String mimeType,
    int? width,
    int? height,
    Map<String, dynamic>? metadata,
  }) => _write(() async {
    _id(sessionId);
    if (bytes.isEmpty ||
        bytes.length > 64 * 1024 * 1024 ||
        !{
          'image/png',
          'image/jpeg',
          'image/webp',
          'image/gif',
          'image/bmp',
        }.contains(mimeType)) {
      throw const FormatException('Unsupported or oversized image attachment');
    }
    final workspace = await getWorkspace(workspaceId);
    final id = const Uuid().v4();
    final suffix = switch (mimeType) {
      'image/jpeg' => '.jpg',
      'image/webp' => '.webp',
      'image/gif' => '.gif',
      'image/bmp' => '.bmp',
      _ => '.png',
    };
    final relative = p.join(
      agentWorkspaceDataName,
      'attachments',
      sessionId,
      id + suffix,
    );
    final file = File(p.join(workspace.directory.path, relative));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return AgentAttachment(
      id: id,
      name: p.basename(name),
      relativePath: relative,
      mimeType: mimeType,
      bytes: bytes.length,
      sha256Hex: sha256.convert(bytes).toString(),
      width: width,
      height: height,
      metadata: metadata,
    );
  });
  Future<Uint8List> readAttachment(
    String workspaceId,
    AgentAttachment attachment,
  ) async {
    final workspace = await getWorkspace(workspaceId);
    if (p.isAbsolute(attachment.relativePath)) {
      throw const FormatException('Invalid attachment path');
    }
    final resolved = await File(
      p.join(
        workspace.directory.path,
        agentWorkspaceReference(attachment.relativePath),
      ),
    ).resolveSymbolicLinks();
    final expectedRoot = await Directory(
      p.join(workspace.agentDirectory.path, 'attachments'),
    ).resolveSymbolicLinks();
    if (!p.isWithin(expectedRoot, resolved)) {
      throw const FormatException('Attachment leaves workspace');
    }
    final bytes = await File(resolved).readAsBytes();
    if (bytes.length != attachment.bytes ||
        sha256.convert(bytes).toString() != attachment.sha256Hex) {
      throw const FormatException(
        'Attachment changed; attach the current image again',
      );
    }
    return bytes;
  }

  Future<File> saveSnapshot(
    String workspaceId,
    String name,
    Map<String, dynamic> draft,
  ) => _write(() async {
    final workspace = await getWorkspace(workspaceId);
    final file = File(
      p.join(
        workspace.agentDirectory.path,
        'snapshots',
        '${const Uuid().v4()}.json',
      ),
    );
    await _atomic(file, {
      'schema': 1,
      'name': name,
      'createdAt': DateTime.now().toIso8601String(),
      'draft': draft,
    });
    return file;
  });
  Future<List<File>> snapshots(String workspaceId) async {
    final workspace = await getWorkspace(workspaceId);
    return (await Directory(
          p.join(workspace.agentDirectory.path, 'snapshots'),
        ).list(followLinks: false).toList())
        .whereType<File>()
        .where((file) => p.extension(file.path) == '.json')
        .toList();
  }

  Future<Map<String, dynamic>> readSnapshot(
    String workspaceId,
    String id,
  ) async {
    _id(id);
    final workspace = await getWorkspace(workspaceId);
    final file = File(
      p.join(workspace.agentDirectory.path, 'snapshots', '$id.json'),
    );
    final canonical = await file.resolveSymbolicLinks();
    final parent = await Directory(
      p.join(workspace.agentDirectory.path, 'snapshots'),
    ).resolveSymbolicLinks();
    if (!p.isWithin(parent, canonical)) {
      throw const FormatException('Snapshot leaves workspace');
    }
    final value = await _read(File(canonical));
    if (value['schema'] != 1 || value['draft'] is! Map) {
      throw const FormatException('Invalid snapshot');
    }
    return value;
  }
}
