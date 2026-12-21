import 'dart:convert';

import '../../core/nai_agent/agent_tool.dart';
import '../models/game_project.dart';
import '../models/rp_project.dart';
import '../models/text_studio/scene_html_sanitizer.dart';
import '../models/text_studio/text_studio_models.dart';
import 'work_library_service.dart';
import 'rp_manual.dart';
import 'rp_simulation.dart';

/// The currently mounted RP Workshop has one active editing buffer.
/// Background sessions keep their own project ID and fall back to disk.
class RpWorkshopBuffer {
  RpDraftBinding? active;
  Future<RpMap> Function(RpProject, RpMap, NaiAgentCancellation)? render;

  void flush(String id) {
    if (active?.flush(id) == false) {
      throw const NaiAgentToolError(
        'conflict',
        'Local changes are pending. Read the project again.',
      );
    }
  }
}

class _RpUndoRecord {
  const _RpUndoRecord({
    required this.beforeJson,
    required this.appliedRevision,
    required this.reason,
  });

  final String beforeJson;
  final int appliedRevision;
  final String reason;
}

class RpDesigner {
  RpDesigner(this.library, this.id, this.buffer, {this.preview, this.gm});
  final RpGmContext? gm;
  final Map<String, String> Function(RpProject, int, String, RpMap, String)?
  preview;

  final WorkLibraryService library;
  final String id;
  final RpWorkshopBuffer buffer;
  _RpUndoRecord? _lastEdit;

  static const tools = ['rp_read', 'rp_edit', 'rp_check', 'rp_art', 'rp_undo'];

  static const editableKeys = {
    'title',
    'description',
    'player',
    'world',
    'guidance',
    'cover',
    'notes',
    'atmosphere',
    'actors',
    'profiles',
    'backgrounds',
    'audio',
    'lore',
    'panels',
    'openings',
    'deck',
    'rules',
    'scenarios',
    'default',
  };

  static const instruction =
      '''You are the Game Designer for the bound W.O.F RP Workshop project. Speak the author's language.
You help design and build complete, playable RP game scripts—not just side panels. You can read and edit every part of the RP project: title & synopsis, world setting, player identity, GM guidance & hidden plot secrets, characters & profiles, multi-opening scripts with per-beat dialogue/stage/audio cues, lorebook entries, side panels (data cards and interactive HTML/SVG micro-scenes), initial action deck & inventory, and art briefs.
Default to a playable prose opening with only the necessary characters and guidance. Start from rp_read(section:quickstart). Only add mechanics when requested or necessary for a concrete persistent consequence. Never add numerical systems, quests, an ending, time, or carry merely for completeness. Do not enable author opt-ins without the author's decision. A rule with no objective is legitimate. After checking rules simulate the reachable route and a blocked alternative using rp_read(section:simulate), including inventory, then render. Check runtime diagnostics. State exactly which steps were local, simulated, or actually played.
Discuss ideas without editing until asked to write or change the draft. Before editing, call rp_read to inspect the current revision, author edits, and focus; read section "guide" whenever you need the exact JSON schema. Use CodeMode for project operations and apply focused atomic changes via rp_edit while preserving manual edits. Use read, write, edit, and bash only for supporting notes in the designer workspace.
Send visual briefs via rp_art (cover, backdrop, portrait, expression, or resource) when artwork is needed; never fabricate media filenames that do not exist in the project. For each author request reuse a task id. Read rp_read guide by chapter or examples by name. After editing run rp_check. Compare rp_read preview (role player, gm or actor ID) using scenario input and state, then render the isolated stage or test a panel. Report actual evidence and unresolved issues. Never run a paid trial or publish automatically.''';

  static final _guide =
      '''Paths are JSON pointers relative to the RP project root (e.g. /title, /world, /openings/0/lines/-, /panels/0).
Editable top-level fields:
- title (string), description (string), cover (existing media filename "<sha256>.png" or "")
- player (string: default player identity/hook), world (string: core world setting), guidance (string: GM rules, pacing, secrets), notes (string: draft-only author notes)
- atmosphere ("none" | "vignette" | "mist" | "embers" | "rain" | "snow" | "static")
- openings: array of {id?:string, lines:[{id?:string, text:string, cues?:{bg?, transition?, blur?, bgm?, amb?, sfx?, vol?, actor?, slot?, pose?, expr?, flip?, scale?, style?, kine?, fx?, silent?, leave?}}]}
  Every opening must keep at least 1 beat. default (int) is the zero-based default opening index.
  Beat cues use existing actor IDs, backdrop IDs (or "off"), and built-in or "custom:<audioId>" sound refs. slot: ${TextStageSlot.values.map((e) => e.wireName).join('|')}. Read rp_read(section:guide, chapter:stage) for timing and inheritance.
- actors: array of TextStageEntity {id, name, kind:"person"|"prop", aliases?:string[], note?:string, defaultSlot?, defaultScale?, poses?:[], variants?:[]}
  profiles: map<actorId, string> holding relationship & personality profiles injected into GM memory.
- backgrounds: array of {id, name, fileName, note?} (only existing project media files).
- audio: array of {id, name, fileName, createdAt} (only existing project media files).
- lore: array of TextLorebookEntry {id?, name, category?, content, keys:string[], secondaryKeys?:string[], triggerMode?:"keyword"|"constant"|"manual", enabled?:bool, priority?:int}
- panels: array of TextStoryBoardCard {id?, title, kind:"text"|"tags"|"kv"|"list"|"meters"|"svg"|"scene", pinToContext?:bool, collapsed?:bool, entries?:map<string,string>, items?:string[], checked?:bool[], meters?:[{label,value,max,unit?}], text?:string, svg?:string, html?:string, sceneState?:map, stateSchema?:map<string,string>, rpFields?:string[]}
  HTML micro-scenes (kind:"scene") must pass strict offline sandbox validation via SceneHtmlSanitizer (no external <script src>, fetch, WebSocket, iframe, or localStorage); SVG cards (kind:"svg") must pass SVG sanitization.
- deck: TextActionDeck {title?, icon?, tone?, size?, tabs:[{id?, title, icon?, items:[{id?, name, hint?, icon?, tone?, meta?, verb?, enabled?:bool, discardable?:bool}]}]}
- rules, scenarios (draft-only), openings[i].options and beat.extra. Use chapters for exact semantics.
Use rp_edit with {revision, reason, ops:[{path, value?, remove?, find?}]}. Use "/-" to append to an existing array. Use "find" + "value" to replace one exact substring inside a string field.''';

  Future<ProgramState> execute(
    String name,
    ProgramState params,
    NaiAgentCancellation cancellation,
  ) async {
    try {
      return await _execute(name, params, cancellation);
    } on FormatException catch (e) {
      throw NaiAgentToolError('invalid_args', e.message);
    } on RangeError {
      throw const NaiAgentToolError(
        'invalid_args',
        'Index out of range. Check opening and beat against overview.',
      );
    }
  }

  Future<ProgramState> _execute(
    String name,
    ProgramState params,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    final isolated =
        name == 'rp_read' &&
        const {
          'simulate',
          'quickstart',
          'preview',
          'render',
        }.contains(params['section']);
    if (!isolated) buffer.flush(id);
    final snapshot = isolated
        ? buffer.active?.current(id) ?? library.rpDraft(id)
        : library.rpDraft(id) ?? buffer.active?.current(id);
    if (snapshot == null) {
      throw const NaiAgentToolError(
        'target_changed',
        'RP project unavailable. Reopen it in Game Workshop.',
      );
    }
    final project = snapshot.project;
    final currentRevision = snapshot.revision;
    if (name == 'rp_edit' || name == 'rp_art' || name == 'rp_undo') {
      if (params['revision'] != currentRevision) {
        _conflict(currentRevision);
      }
    }
    if (name == 'rp_read' && params['section'] == 'render') {
      final render = buffer.render;
      if (render == null || buffer.active?.current(id) == null) {
        throw const NaiAgentToolError(
          'unavailable',
          'Open this project in Workshop.',
        );
      }
      final output = await render(project, params, cancellation);
      cancellation.check();
      if (library.rpDraft(id)?.revision != currentRevision &&
          buffer.active?.current(id)?.revision != currentRevision) {
        _conflict(library.rpDraft(id)?.revision ?? 0);
      }
      final png = output.remove('png');
      final result = naiAgentTextResult({
        'revision': currentRevision,
        ...output,
        if (params['_visionUnavailable'] is String)
          'imageResult': {
            'available': false,
            'rendered': png is String,
            'reason': params['_visionUnavailable'],
          },
        if (params['image'] == true)
          'imageResult': png is String
              ? {
                  'available': true,
                  'delivery': 'CodeMode.image',
                  'mimeType': 'image/png',
                  'use':
                      'Vision only. Call image(result.image) inside CodeMode.',
                }
              : {
                  'available': false,
                  'reason':
                      'No image returned by the native renderer. Check the WebView and retry.',
                },
      });
      if (png is String && params['image'] == true) {
        result['content'] = <RpMap>[
          ...rpRows(result['content']),
          {'type': 'image', 'data': png, 'mimeType': 'image/png'},
        ];
      }
      return result;
    }
    final response = switch (name) {
      'rp_read' => _read(project, currentRevision, params),
      'rp_edit' => _edit(project, currentRevision, params),
      'rp_check' => _check(project, currentRevision),
      'rp_art' => _art(project, currentRevision, params),
      'rp_undo' => _undo(project, currentRevision, params['task'] as String?),
      _ => throw const NaiAgentToolError(
        'unknown',
        'Unavailable RP designer operation',
      ),
    };
    return naiAgentTextResult({'revision': currentRevision, ...response});
  }

  ProgramState _read(RpProject p, int revision, ProgramState params) {
    final section = params['section'] as String? ?? 'overview';
    if (section == 'quickstart') {
      return {'version': '2.2', 'quickstart': rpQuickstart};
    }
    if (section == 'simulate') {
      return {'simulation': simulateRp(p, params, gm: gm)};
    }
    if (section == 'guide') {
      return {
        'revision': revision,
        'guide': _guide,
        ...rpManual(params['chapter'] as String?),
      };
    }
    if (section == 'assets') {
      final uses = p.mediaUses;
      return {
        'embedded': RpComponentMedia.scan(p).map((e) => e.toJson()).toList(),
        'files': {
          for (final e in uses.entries)
            e.key: {
              'uses': e.value,
              'indirectOnly': p.indirectOnly(e.value),
              'bytes': library.rpMedia(e.key).existsSync()
                  ? library.rpMedia(e.key).lengthSync()
                  : null,
            },
        },
      };
    }
    if (section == 'examples') return rpExamples(params['chapter'] as String?);
    if (section == 'preview') {
      final inspect = preview;
      if (inspect == null) {
        throw const NaiAgentToolError(
          'unavailable',
          'Preview requires a workshop service.',
        );
      }
      final opening = params['opening'] as int? ?? p.defaultOpening;
      if (opening < 0 || opening >= p.openings.length) {
        throw const NaiAgentToolError(
          'invalid_args',
          'Opening index out of range',
        );
      }
      final role = params['role'] ?? 'gm';
      final roles = [
        'player',
        'gm',
        ...p.resolveOpening(opening).actors.map((e) => e.id),
      ];
      if (!roles.contains(role)) {
        throw FormatException('role: expected one of ${roles.join(", ")}');
      }
      final access = rpOpeningAccess(
        p,
        opening,
        rpProgressInput(p, params['progress']),
      );
      if (params['respectLocks'] == true) requireRpAccess(access);
      return {
        'access': access,
        'revision': revision,
        'preview': inspect(
          p,
          opening,
          params['input'] as String? ?? '',
          rpMap(params['state']),
          params['role'] as String? ?? 'gm',
        ),
      };
    }
    if (section == 'design') {
      final path = params['path'] as String? ?? '';
      final root = jsonDecode(p.encode()) as Map<String, dynamic>;
      return {
        'revision': revision,
        'path': path,
        'value': _rpLookup(root, _rpParts(path)),
      };
    }
    final artProjectId = 'rp:${p.id}';
    return {
      'revision': revision,
      'id': p.id,
      'title': p.title,
      'description': p.description,
      'atmosphere': p.atmosphere,
      'cover': p.cover,
      'focus': buffer.active?.focus(id),
      'projectFiles': library.rpDesignerFiles(id).path,
      'hasPlayer': p.player.trim().isNotEmpty,
      'hasWorld': p.world.trim().isNotEmpty,
      'hasGuidance': p.guidance.trim().isNotEmpty,
      'notesLength': p.notes.length,
      'defaultOpening': p.defaultOpening,
      'openings': [
        for (final (i, o) in p.openings.indexed)
          {
            'index': i,
            'id': o.id,
            'lines': o.lines.length,
            'preview': o.lines
                .map((l) => l.text.trim())
                .where((t) => t.isNotEmpty)
                .take(2)
                .join(' / '),
          },
      ],
      'actors': [
        for (final a in p.actors)
          {
            'id': a.id,
            'name': a.name,
            'kind': a.kind.name,
            'hasProfile': (p.profiles[a.id] ?? '').trim().isNotEmpty,
            'poses': [for (final pose in a.poses) pose.id],
            'expressions': [for (final v in a.variants) v.id],
          },
      ],
      'backgrounds': [
        for (final bg in p.backgrounds)
          {'id': bg.id, 'name': bg.name, 'fileName': bg.fileName},
      ],
      'audio': [
        for (final a in p.audio)
          {
            'id': a.id,
            'name': a.name,
            'customRef': a.customRef,
            'fileName': a.fileName,
          },
      ],
      'lore': [
        for (final entry in p.lore)
          {
            'id': entry.id,
            'name': entry.name,
            'category': entry.category,
            'keys': entry.keys,
            'triggerMode': entry.triggerMode.name,
            'enabled': entry.enabled,
          },
      ],
      'panels': [
        for (final card in p.panels)
          {
            'id': card.id,
            'title': card.title,
            'kind': card.kind.name,
            'pinToContext': card.pinToContext,
          },
      ],
      'deckTabs': [
        for (final tab in p.deck.tabs)
          {'id': tab.id, 'title': tab.title, 'items': tab.items.length},
      ],
      'artBriefs': [
        for (final job in library.artBriefs(artProjectId)) job.brief,
      ],
      'canUndo':
          _lastEdit?.appliedRevision == revision ||
          library
                  .rpHistory(id, before: revision, limit: 1)
                  .firstOrNull
                  ?.source ==
              'designer',
    };
  }

  ProgramState _check(RpProject p, int revision) {
    final diagnostics = rpDiagnostics(p);
    final issues = <String>[
      for (final d in diagnostics)
        if (d['severity'] == 'error') d['path'] as String,
    ];
    final warnings = <String>[
      for (final d in diagnostics)
        if (d['severity'] == 'warning') d['path'] as String,
    ];
    if (p.title.trim().isEmpty) {
      issues.add('title_empty');
    }
    for (final (i, o) in p.openings.indexed) {
      if (o.lines.every((l) => l.text.trim().isEmpty)) {
        issues.add('opening_${i}_empty');
      }
    }
    final broken = p.brokenRefs.toSet().toList();
    if (broken.isNotEmpty) {
      issues.add('broken_refs');
    }
    final invalidPanels = <String>[];
    for (final card in p.panels) {
      if (card.isScene) {
        final v = SceneHtmlSanitizer.validateSceneHtml(card.html);
        if (!v.ok) {
          invalidPanels.add(
            '${card.title}: ${v.errors.isNotEmpty ? v.errors.join("; ") : "invalid_html"}',
          );
        }
      } else if (card.kind == TextStoryBoardCardKind.svg &&
          SceneHtmlSanitizer.sanitizeBoardSvg(card.svg) == null) {
        invalidPanels.add('${card.title}: invalid_svg');
      }
    }
    if (invalidPanels.isNotEmpty) {
      issues.add('invalid_panels');
    }
    final missingMedia = <String>[];
    final allMedia = {
      ...p.images,
      ...p.audio.map((a) => a.fileName),
      if (p.cover.isNotEmpty) p.cover,
    };
    for (final name in allMedia) {
      try {
        if (!library.rpMedia(name).existsSync()) {
          missingMedia.add(name);
        }
      } on FormatException {
        missingMedia.add(name);
      }
    }
    if (missingMedia.isNotEmpty) {
      issues.add('missing_media');
    }
    if (p.world.trim().isEmpty) warnings.add('world_empty');
    if (p.guidance.trim().isEmpty) warnings.add('guidance_empty');
    for (final a in p.actors) {
      if ((p.profiles[a.id] ?? '').trim().isEmpty) {
        warnings.add('actor_missing_profile:${a.name}');
      }
    }
    return {
      'revision': revision,
      'readyToPublish': issues.isEmpty,
      'diagnostics': diagnostics,
      'issues': issues,
      'warnings': warnings,
      'suggestions': [
        for (final d in diagnostics)
          if (d['severity'] == 'suggestion') d['path'],
      ],
      'brokenRefs': broken,
      'invalidPanels': invalidPanels,
      'missingMedia': missingMedia,
      'stats': {
        'openings': p.openings.length,
        'beats': p.openings.fold<int>(0, (n, o) => n + o.lines.length),
        'actors': p.actors.length,
        'lore': p.lore.length,
        'panels': p.panels.length,
        'deckTabs': p.deck.tabs.length,
      },
    };
  }

  ProgramState _art(RpProject p, int revision, ProgramState params) {
    final artProjectId = 'rp:${p.id}';
    final references = List<String>.from(params['references'] ?? const []);
    final available = <String>{
      for (final file in {...p.images, if (p.cover.isNotEmpty) p.cover})
        if (file.length >= 64) file.substring(0, 64),
      for (final b in library.artBriefs(artProjectId)) ...[
        ...b.references,
        ...b.deliveries,
      ],
    };
    final role = ArtRole.values
        .where((r) => r.name == params['role'])
        .firstOrNull;
    final name = (params['name'] as String? ?? '').trim();
    if (role == null ||
        references.any((e) => !available.contains(e)) ||
        name.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_brief',
        'Check role (cover, banner, backdrop, portrait, expression, resource, style), name, and project references.',
      );
    }
    final job = GameArtBrief(
      project: artProjectId,
      role: role,
      name: name,
      note: params['note'] as String? ?? '',
      width: (params['width'] as num).toInt(),
      height: (params['height'] as num).toInt(),
      target: params['target'] as String? ?? '',
      references: references,
    );
    library.requestArt(job);
    return {'revision': revision, 'requested': job.brief};
  }

  ProgramState _edit(RpProject p, int currentRevision, ProgramState params) {
    final beforeJson = p.encode();
    final data = jsonDecode(beforeJson) as Map<String, dynamic>;
    data.putIfAbsent('rules', () => <String, dynamic>{});
    data.putIfAbsent('scenarios', () => <String, dynamic>{});
    for (final entry in (data['openings'] as List).whereType<RpMap>()) {
      entry.putIfAbsent('options', () => <String, dynamic>{});
    }
    final touchedTopKeys = <String>{};
    late final RpProject next;
    try {
      for (final rawOp in params['ops'] as List) {
        final op = Map<String, dynamic>.from(rawOp as Map);
        final top = _rpApply(data, op);
        touchedTopKeys.add(top);
      }
      final normalized = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
      _normalizeDraftJson(normalized);
      next = RpProject.decode(jsonEncode(normalized));
      for (final card in next.panels) {
        if (card.isScene) {
          final result = SceneHtmlSanitizer.validateSceneHtml(card.html);
          if (!result.ok) {
            throw FormatException(
              'Invalid HTML micro-scene "${card.title}": ${result.errors.isNotEmpty ? result.errors.join("; ") : "rejected"}',
            );
          }
        } else if (card.kind == TextStoryBoardCardKind.svg &&
            SceneHtmlSanitizer.sanitizeBoardSvg(card.svg) == null) {
          throw FormatException('Invalid SVG panel "${card.title}"');
        }
      }
      for (final file in {
        ...next.images,
        ...next.audio.map((a) => a.fileName),
        if (next.cover.isNotEmpty) next.cover,
      }) {
        if (!library.rpMedia(file).existsSync()) {
          throw FormatException('Missing project media: $file');
        }
      }
    } on FormatException catch (e) {
      throw NaiAgentToolError('invalid_project', e.message);
    } on ArgumentError catch (e) {
      throw NaiAgentToolError(
        'invalid_project',
        e.message?.toString() ?? 'Invalid RP project value',
      );
    } on TypeError {
      throw const NaiAgentToolError(
        'invalid_project',
        'Unexpected field type or missing required field. Read rp_read(section:"guide").',
      );
    }
    final afterJson = next.encode();
    if (afterJson == beforeJson) {
      return {
        'revision': currentRevision,
        'changed': const <String>[],
        'brokenRefs': next.brokenRefs.toSet().toList(),
      };
    }
    final savedRevision = library.saveRpDraft(
      next,
      currentRevision,
      origin: 'designer',
      initial: beforeJson,
      task: (params['task'] as String? ?? '').trim(),
      reason: (params['reason'] as String? ?? '').trim(),
    );
    if (savedRevision == null) {
      final latest = library.rpDraft(id)?.revision ?? currentRevision;
      _conflict(latest);
    }
    _lastEdit = _RpUndoRecord(
      beforeJson: beforeJson,
      appliedRevision: savedRevision,
      reason: (params['reason'] as String? ?? '').trim(),
    );
    buffer.active?.replace(next, savedRevision);
    return {
      'revision': savedRevision,
      'changed': touchedTopKeys.toList(),
      'brokenRefs': next.brokenRefs.toSet().toList(),
    };
  }

  ProgramState _undo(RpProject p, int currentRevision, String? task) {
    final recent = library
        .rpHistory(id, before: currentRevision, limit: 1)
        .firstOrNull;
    final record =
        _lastEdit ??
        (recent != null &&
                recent.source == 'designer' &&
                recent.number == currentRevision - 1
            ? _RpUndoRecord(
                beforeJson: library.rpPast(id, recent.number)!.encode(),
                appliedRevision: currentRevision,
                reason: recent.reason,
              )
            : null);
    if (record == null || record.appliedRevision != currentRevision) {
      throw const NaiAgentToolError(
        'conflict',
        'No matching designer edit to undo at this revision.',
      );
    }
    var restored = RpProject.decode(record.beforeJson);
    var count = 1;
    if (task != null) {
      final batch = library
          .rpHistory(id, before: currentRevision, limit: currentRevision + 1)
          .takeWhile((r) => r.source == 'designer' && r.task == task)
          .toList();
      if (task.trim().isEmpty ||
          batch.isEmpty ||
          batch.last.number != currentRevision - batch.length) {
        throw const NaiAgentToolError(
          'conflict',
          'Task is no longer the latest uninterrupted edit.',
        );
      }
      count = batch.length;
      restored = library.rpPast(id, batch.last.number)!;
    }
    final savedRevision = library.saveRpDraft(
      restored,
      currentRevision,
      origin: 'undo',
      reason: record.reason,
    );
    if (savedRevision == null) {
      final latest = library.rpDraft(id)?.revision ?? currentRevision;
      _conflict(latest);
    }
    _lastEdit = null;
    buffer.active?.replace(restored, savedRevision);
    return {'revision': savedRevision, 'undone': true, 'edits': count};
  }

  Never _conflict(int latestRevision) => throw NaiAgentToolError(
    'conflict',
    'RP draft changed. Read current revision before editing again.',
    {'revision': latestRevision},
  );
}

void _normalizeDraftJson(Map<String, dynamic> data) {
  final openings = data['openings'];
  if (openings is List) {
    for (final o in openings) {
      if (o is Map<String, dynamic>) {
        if ((o['id'] as String? ?? '').trim().isEmpty) o['id'] = rpId();
        final lines = o['lines'];
        if (lines is List) {
          for (final b in lines) {
            if (b is Map<String, dynamic>) {
              if ((b['id'] as String? ?? '').trim().isEmpty) b['id'] = rpId();
              b['text'] = b['text'] is String ? b['text'] : '';
              if (b['cues'] is! Map) {
                b['cues'] = <String, String>{};
              } else {
                b['cues'] = {
                  for (final e in (b['cues'] as Map).entries)
                    if (e.value != null && e.value.toString().isNotEmpty)
                      e.key.toString(): e.value.toString(),
                };
              }
            }
          }
        }
      }
    }
  }
  final lore = data['lore'];
  if (lore is List) {
    for (final e in lore) {
      if (e is Map<String, dynamic>) {
        if ((e['id'] as String? ?? '').trim().isEmpty) e['id'] = rpId();
      }
    }
  }
  final panels = data['panels'];
  if (panels is List) {
    final nowIso = DateTime.now().toIso8601String();
    for (final c in panels) {
      if (c is Map<String, dynamic>) {
        if ((c['id'] as String? ?? '').trim().isEmpty) c['id'] = rpId();
        if (c['updatedAt'] == null) c['updatedAt'] = nowIso;
      }
    }
  }
  final actors = data['actors'];
  if (actors is List) {
    for (final a in actors) {
      if (a is Map<String, dynamic>) {
        if ((a['id'] as String? ?? '').trim().isEmpty) a['id'] = rpId();
      }
    }
  }
  final deck = data['deck'];
  if (deck is Map<String, dynamic>) {
    final tabs = deck['tabs'];
    if (tabs is List) {
      for (final t in tabs) {
        if (t is Map<String, dynamic>) {
          if ((t['id'] as String? ?? '').trim().isEmpty) t['id'] = rpId();
          final items = t['items'];
          if (items is List) {
            for (final it in items) {
              if (it is Map<String, dynamic> &&
                  (it['id'] as String? ?? '').trim().isEmpty) {
                it['id'] = rpId();
              }
            }
          }
        }
      }
    }
  }
}

Never _rpBadPath() => throw const NaiAgentToolError(
  'invalid_path',
  'Read the current RP draft and use an existing JSON pointer or append with /-.',
);

List<String> _rpParts(String path) {
  if (path.isEmpty) return [];
  if (!path.startsWith('/')) _rpBadPath();
  return path
      .substring(1)
      .split('/')
      .map((e) => e.replaceAll('~1', '/').replaceAll('~0', '~'))
      .toList();
}

int _rpIndex(List items, String key) {
  final index = int.tryParse(key);
  if (index == null || index < 0 || index >= items.length) _rpBadPath();
  return index;
}

dynamic _rpLookup(dynamic value, Iterable<String> path) {
  for (final key in path) {
    value = switch (value) {
      final List list => list[_rpIndex(list, key)],
      final Map map when map.containsKey(key) => map[key],
      _ => _rpBadPath(),
    };
  }
  return value;
}

String _rpApply(Map<String, dynamic> data, Map<String, dynamic> op) {
  final rawPath = op['path'];
  if (rawPath is! String) _rpBadPath();
  final path = _rpParts(rawPath);
  if (path.isEmpty || !RpDesigner.editableKeys.contains(path.first)) {
    _rpBadPath();
  }
  final top = path.first;
  final key = path.removeLast();
  final container = _rpLookup(data, path);
  final remove = op['remove'] == true;
  if (!remove && !op.containsKey('value')) _rpBadPath();
  dynamic value = op['value'];
  if (op['find'] case final String find) {
    final text = _rpLookup(container, [key]);
    if (text is! String ||
        value is! String ||
        find.isEmpty ||
        !text.contains(find) ||
        text.indexOf(find) != text.lastIndexOf(find)) {
      throw const NaiAgentToolError(
        'not_unique',
        'The exact fragment must match once.',
      );
    }
    value = text.replaceFirst(find, value);
  }
  if (container is Map) {
    if (remove) {
      if (!container.containsKey(key)) _rpBadPath();
      container.remove(key);
    } else {
      container[key] = value;
    }
  } else if (container is List) {
    if (remove) {
      container.removeAt(_rpIndex(container, key));
    } else if (key == '-') {
      container.add(value);
    } else {
      container[_rpIndex(container, key)] = value;
    }
  } else {
    _rpBadPath();
  }
  return top;
}
