import '../models/rp_project.dart';
import '../models/text_studio/text_studio_models.dart';
import '../models/text_studio/scene_html_sanitizer.dart';

part 'rp_lint.dart';

const rpQuickstart = [
  'Start with a title, one playable opening and a person or situation. Add world, cast or private guidance only if useful. No rules, goals, meters or ending required.',
  'Companionship and romance can use prose and the existing memory system. Do not turn feelings into numbers by default.',
  'For a finite story add a goal or an authored ending. For mysteries use facts and items only where consistent ownership or a check matters. For survival add clocks and costs only when time or scarcity actually changes play.',
  'Start with a single source of truth. Never turn on custom endings, real time or carry without the author choosing it. No mandatory objective.',
  'Check the draft and preview the player view. For authored rules simulate one success and one denial. For interactive scenes test render before and after a lock. Do not publish or run paid trials automatically.',
];

const _order = [
  'Keys are registered state ids (including automatic, URI-encoded cardId/field and deck/itemId), or read-only @turn, @minutes, @day (1-based), @time (minute of day). When links maps a field, conditions use the target id, not the source path. Reserve @ and generated paths. opening:, award:, ending: belong to opening requirements, not conditions.',
  'On a local action the host checks version, conditions and limits, atomically applies set/add, charges minutes only in action mode, then processes events and goals and forced endings. No automatic GM call. Never charge a settled item twice. A narrative attempt only submits input, never applies local costs.',
  'GM panel tools update the working story during the turn. A pinned card needs rpFields authorization and a writable binding. Named gm/both states can be written directly via the reply without a panel. Use one writer per value. The final rp-update.set uses absolute values and is applied after tools. The host advances the turn/clock, processes events by at (ties in author order, schedule after events), remembers facts, updates goals, checks forced then selected endings, and commits. Rejected replies roll back the turn, not earlier committed actions.',
  'During generation or pause scene writes, sends and fills are refused immediately, never queued. Subscribe with onGenerating and onPause. After release read the authoritative value from onState. Local scene patches update bindings, goals and forced endings without advancing time.',
];

/// Always return a machine-readable capability list from the running build.
Map<String, dynamic> rpManual(String? chapter) {
  final slots = TextStageSlot.values.map((s) => s.wireName).toList();
  final book = <String, String>{
    'engine':
        'Read overview and design before editing. Author notes are never played. Keep one task ID across a request. Edits are revision-checked. Save, test a copy, and let the author choose when to publish.',
    'cast':
        'player starts with a name, followed by description on new lines. world and profiles feed background. Put secrets in guidance only. Actor id is stable. Use an existing pose/variant. Verify the same beat in player view.',
    'openings':
        'rules.startMode: default, pick or random. Each opening has options: title, description, stageChoices (optional text, one player choice per line, use 「…」 for dialogue; these are opening actions for the GM), cover, tags (string or string array, normalized to text), identity (fixed/name/free/roles), roles [{name,profile}], knowledge, world/guidance supplements, overrides {player,world,guidance,profiles,lore,panels,actors,deck}, initial {stateId:value}, rules, endings [ids], requires [opening:id,ending:id,award:id], any, count, locked (show/hint/hidden), hint. Keep an unlocked path. Carry is OFF unless rules.inherit=true and options.carry explicitly lists state ids or memory:id. Never assume a source save.',
    'goals':
        'rules.goals [{id,name,kind:core|phase|dynamic,visibility:public|discover|private,status:active|hidden|completed|failed|abandoned,when}]. endings [{id,name,guidance,when,forced?,after:end|epilogue|free|chapter}]. Conditions are arrays [{key,op,value}], operators ==,!=,>,>=,<,<=,contains. any=true for OR. Forced needs a nonempty condition. No invented endings unless allowNewEnding is explicitly enabled by the author. Test once with and without prerequisites.',
    'state':
        'rules.states [{id,name,type,value,min?,max?,options?,owner:gm|component|both,private?,core?}]. rules.links maps encoded cardId/field or deck/itemId to a state id. Default fields register automatically. Never bind private data. rules.actions [{id,name,item?,when,add:{id:number},set:{id:value},minutes}]. rules.clock: off (default), turn, action, schedule, real (wall clock on resume) or gm. start/step in minutes. rules.events [{id,at,when,repeat?,daily?,delay?,cooldown?,prompt,add,set}]. rules.schedule rows {id,at,actor,location,who,prompt,set} advance daily with the clock. @turn @minutes @time @day are time keys. Test boundary, insufficient quantity, retry.',
    'panels':
        'pinToContext defaults to true. It sends non-empty summaries; editable rpFields can still appear in the allowed field list even if the list is empty. Only fields named in rpFields are writable by the GM through story_stage on prepared cards. Fields: text, items for list/tags, entry names for kv, meter labels for meters, primitive sceneState keys for scene, none for svg. Allow only intended changes. Use one source of truth.',
    'html':
        'Use self-contained sanitized HTML/CSS/JS. window.storyHost.getState(), onState(cb), setState(patch), sendAction(text,"do"|"say"), fillInput(text,mode), isGenerating, isPaused, onTheme(cb). Use sendAction for narrative attempts. Never rely on remote assets, browser storage or direct access to GM secrets. Supply summary, stateSchema, sceneState, rpFields. Test with section render and selectors.',
    'deck':
        'Tabs contain items with stable IDs, verb, meta, hint and enabled/discardable. Link deck/itemId to an item quantity and set action.item to the same itemId for local handling. Never decrement again in the GM response. Unbound narrative items stage an action for the GM.',
    'stage':
        'Background, expression, pose, slot, scale, flip, style and kine persist. Mark a still background cg:true for a full-screen illustration without character sprites until the backdrop changes. A background may carry a bundled world key (e.g. afterTheEbb or afterTheEbb/alt) and needs its normal fallback fileName. Leave blanks to retain, none resets style/kine, leave removes the actor. fx and sfx fire once. Each beat may carry extra [{actor,expr,slot,fx,when:"before"|"after",anchor?,wait?}] (wait in ms, anchor before exact text). Choose slots from the registry. Validate anchor after prose edits. rules.presets [{name,cues}].',
    'audio':
        'bgm is one cross-faded track, amb layers accumulate, sfx is transient. off clears music/ambience. Use custom:<audioId> or a registered sound. vol 0..1, per-track bgmVol/ambVol/sfxVol, fade in ms. Recheck by replay, not by scrubbing.',
    'lore':
        'Use triggerMode keyword, constant or manual. Keywords scan recent turns and input. Secondary keys, recursion, delays, cooldown and token budget affect delivery. Compare preview with and without the trigger phrase.',
    'memory':
        'GM emits selected memories in the same response. Reuse fact id for changes. Preserve original witness names, facts, misconceptions, commitments and unresolved threads separately. Private by default. rules.retention maps character name to 0.1..10. Retrieve branch history via story_stage recall. Do not edit live saves.',
    'gm':
        'Inspect first turn and subsequent delta using preview. GM gets background, pinned cards, the visible deck, stage, triggered lore, private guidance, state and recall. Direction is subtle/natural/rich/dramatic. No extra model job for automatic direction. Preview cannot predict the reply.',
    'art':
        'Use existing fileName hashes only. Reference assets via rp_art with revision and dimensions. Never invent generated files. Check assets and broken references before handoff.',
    'saves':
        'Draft, published edition, test run and player save are separate. Replay through an isolated copy. Restoring a checkpoint must restore state and memories. Achievements in rules.awards [{id,name,when,kind,locked,description}] (kind achievement/art/person/scene/music/secret/item/title; set cover, person actor id, scene opening id or lines, track custom:<id>; locked hidden/question/hint/show) belong to the work, not the branch.',
    'diagnostics':
        'Check revision, then run rp_check. Inspect preview as player, gm and actor id. Test low/high state, each opening, missing requirements and allowed choices. render returns layout data and optional PNG. Report static checks, simulated cases and actual play separately. No automatic paid trial.',
  };
  final recipes = <String, (String, String, String)>{
    'engine': (
      'school',
      'Draft only until an author publishes a new edition. Review revision before every edit.',
      'Start with one sentence. Verify it reopens unchanged and that a draft note is absent from player and GM previews.',
    ),
    'cast': (
      'romance',
      'A player description belongs to the selected opening. NPC profiles are GM material.',
      'Switch the role from player to an NPC id. Confirm no other private profile appears.',
    ),
    'openings': (
      'loop',
      'options.initial overrides defaults. Only an explicit, selected carry source may override those values. Empty endings means no authored endings.',
      'Inspect every reachable path with an empty collection first. Test a second run without inheritance.',
    ),
    'goals': (
      'detective',
      'A goal can be active without an ending. Forced endings require conditions. Secrets stay hidden by default.',
      'Compare level 0 and 1 using preview. The clue unlocks only the matching objective.',
    ),
    'state': (
      'survival',
      'The host validates the entire change. Explicit local actions are atomic. Time defaults to off.',
      'Apply move at 0 and 1. At 0 the action must be locked. At 1 verify the single decrement and elapsed time.',
    ),
    'panels': (
      'romance',
      'Keep card IDs stable. Bound values belong to one run and follow checkpoint restores.',
      'Compare the instrument with its meter in two state overrides. Both must show the same number.',
    ),
    'html': (
      'lock',
      'Use a local scene for presentation. A player message is an attempt. Keep secrets and final authority in host rules.',
      'Run steps with both matching and wrong values. Check outgoing actions, state and layout.',
    ),
    'deck': (
      'survival',
      'Catalog IDs are permanent. The host applies a bound quantity once and disables exhausted items.',
      'Use the item once. Inspect meta, zero quantity, retry and an earlier save.',
    ),
    'stage': (
      'horror',
      'A cue is attached to a beat. Snapshot restore skips one-shot effects.',
      'Render before and after setting level below 30. Recheck at widths 360 and 1024.',
    ),
    'audio': (
      'horror',
      'Only registered sound IDs are playable. Omission retains persistent tracks. A preview does not write to saves.',
      'Audition once, replay two beats and seek back. A snapshot must not replay an old one-shot.',
    ),
    'lore': (
      'detective',
      'Only triggered, enabled context goes into the prompt. Story-level entries are local to a run.',
      'Compare the input with and without the keyword in the preview and check matchedKey.',
    ),
    'memory': (
      'loop',
      'Only current-route facts enter recall. NPC knowledge uses who and retention. Private entries never enter the journal.',
      'Compare public and private recollections. Restore the previous checkpoint and check that a later fact disappears.',
    ),
    'gm': (
      'phone',
      'GM receives player input, private rules and selected history. Use the reply for narration and direction.',
      'Check fillInput in render. Compare the first request to the delta and never submit a paid trial.',
    ),
    'art': (
      'space',
      'Only local registered resources are accepted. Do not synthesize paths or change the active version.',
      'Read assets, verify references and byte sizes, then render the scene to check missing art.',
    ),
    'saves': (
      'loop',
      'Progress is work-scoped. Trial sessions have no awards. New starts do not copy whole saves.',
      'Compare two openings, restore once and verify only declared carry keys survive.',
    ),
    'diagnostics': (
      'phone',
      'Independent preview only. Use real rendered metrics for layout and a human playthrough for prose quality.',
      'Try #missing, then the returned steps. Report errors with exact paths and repeat the repaired case.',
    ),
  };
  if (chapter != null && !book.containsKey(chapter)) {
    throw const FormatException('Unknown chapter');
  }
  return {
    'version': '2.2',
    'testing': {
      'progress':
          'Pass progress as a list of opening:id, ending:id and award:id. Check access, missing, missingEndings and visible. Author preview can inspect locked starts. respectLocks:true enforces player access. A locked hint appears even with a single playable choice in pick mode.',
      'cycles':
          'simulate steps can include {kind:newGame, opening:1, inherit:true}. Progress persists. New game checks requirements unless bypass:true. Only explicitly enabled, selected carry values and memory guidance survive. reset returns to the original scenario. No fixed step count.',
      'inspect':
          'simulate inspect:memory returns objective history, journal, NPC impressions and chapters. inspect:gm and input return the next full game prompt with default settings, no live history or credentials. inspect:all combines them. Ask only when needed.',
      'scene':
          'An undeclared scene key is component-local, not shared. strictFields:true rejects it. Declare local keys in sceneState or stateSchema. GM minutes only advance a gm clock. Check ignoredMinutes.',
      'render':
          'Use panel:id for a card, or surface:stage/player/openings/deck/goals/ending/collection. Supply simulate:[...] for the post-action picture and steps:[{selector,phase,value}] for HTML interaction. Only vision models should request image:true. In CodeMode, use if(result.image) image(result.image). Print only result.imageResult for status. Never print the base64 data.',
    },
    'quickstart': rpQuickstart,
    if (chapter == null ||
        const {'engine', 'state', 'gm', 'deck', 'html'}.contains(chapter))
      'resolution': _order,
    'cueFields': {
      'style': 'styles',
      'kine': 'motion',
      'fx': 'effects',
      'transition': TextStageBgTransition.values.map((e) => e.name).toList(),
      'blur': ['true', 'false'],
    },
    if (chapter == 'state' || chapter == null) ...{
      'enumExample': {
        'id': 'weather',
        'name': 'Weather',
        'type': 'enum',
        'options': ['rain', 'clear'],
        'value': 'rain',
        'core': false,
        'owner': 'gm',
      },
      'core':
          'Named visible state defaults to core and is sent each turn. core:false sends it on change or name match. It remains queryable via story_stage. This never grants write access or overrides privacy.',
    },
    if (chapter == 'html' || chapter == null)
      'hostMembers': SceneHtmlSanitizer.hostMembers.toList(),
    'simulate': {
      'section': 'simulate',
      'opening': 0,
      'state': {'keys': 1},
      'steps': [
        {'kind': 'item', 'id': 'key'},
        {'kind': 'action', 'id': 'wait'},
        {
          'kind': 'scene',
          'id': 'panel',
          'patch': {'value': 1},
        },
        {
          'kind': 'turn',
          'reply': {'ending': 'exit'},
        },
        {'kind': 'reset'},
      ],
    },
    'renderTest': {
      'section': 'render',
      'panel': 'panel',
      'steps': [
        {'selector': '#use', 'phase': 'paused'},
        {'selector': '#use', 'phase': 'generating'},
        {'selector': '#use', 'phase': 'ready'},
      ],
    },
    'chapters': book.keys.toList(),
    'slots': slots,
    'styles': TextStageSpriteStyle.values.map((s) => s.wireName).toList(),
    'motion': TextStageBodyKine.values.map((s) => s.wireName).toList(),
    'effects': TextStageSpriteFx.values.map((s) => s.wireName).toList(),
    'types': RpRun.types.toList(),
    'panels': TextStoryBoardCardKind.values.map((k) => k.name).toList(),
    'ambient': kTextBuiltinAmbSounds.map((s) => s.id).toList(),
    'sfx': kTextBuiltinSfxSounds.map((s) => s.id).toList(),
    if (chapter != null) ...{
      'chapter': book[chapter],
      'scope': recipes[chapter]!.$2,
      'verify': recipes[chapter]!.$3,
      'example': {'section': 'examples', 'chapter': recipes[chapter]!.$1},
      'workflow': [
        'read current design and revision',
        'adapt the example fields without overwriting unrelated content',
        'rp_check',
        'rp_read preview',
        'rp_read simulate',
        'rp_read render',
      ],
    },
  };
}

List<RpMap> rpDiagnostics(RpProject p) {
  final results = <RpMap>[];
  void issue(String path, String message, [String severity = 'error']) =>
      results.add({'path': path, 'message': message, 'severity': severity});
  void unique(Iterable<String> ids, String path) {
    final seen = <String>{};
    for (final v in ids) {
      if (v.trim().isEmpty || !seen.add(v)) {
        issue(path, 'Missing or duplicate ID "$v"');
      }
    }
  }

  for (final media in RpComponentMedia.scan(p)) {
    if (media.broken) {
      issue(media.paths.first, 'Missing or invalid ${media.mime}', 'warning');
    }
  }
  for (final (i, a) in rpRows(p.rules['awards']).indexed) {
    final k = a['kind'], path = '/rules/awards/$i';
    if (k == 'scene' &&
        !p.openings.any((o) => o.id == a['scene']) &&
        rpRows(a['lines']).isEmpty) {
      issue(path, 'Missing scene');
    }
    if (k == 'person' && !p.actors.any((o) => o.id == a['person'])) {
      issue(path, 'Missing actor');
    }
    if (k == 'music' && !p.audio.any((o) => o.customRef == a['track'])) {
      issue(path, 'Missing music track');
    }
    if (k == 'art' && (a['cover'] ?? '') == '') {
      issue(path, 'Missing illustration');
    }
  }
  unique(p.openings.map((o) => o.id), '/openings');
  unique(p.actors.map((a) => a.id), '/actors');
  unique(p.panels.map((a) => a.id), '/panels');
  unique(p.audio.map((a) => a.id), '/audio');
  unique(p.backgrounds.map((a) => a.id), '/backgrounds');
  final open = <String>{};
  for (var pass = 0; pass < p.openings.length; pass++) {
    for (final entry in p.openings) {
      final required = rpStrings(entry.options['requires']);
      bool ok(String s) => open.contains(s);
      if (open.where((s) => s.startsWith('ending:')).length <
          (entry.options['count'] as int? ?? 0)) {
        continue;
      }
      if (required.isNotEmpty &&
          !(entry.options['any'] == true
              ? required.any(ok)
              : required.every(ok))) {
        continue;
      }
      open.add('opening:${entry.id}');
      final rules = {...p.rules, ...rpMap(entry.options['rules'])};
      for (final e in rpRows(rules['endings'])) {
        if (!entry.options.containsKey('endings') ||
            rpStrings(entry.options['endings']).contains(e['id'])) {
          open.add("ending:${e['id']}");
        }
      }
      for (final e in rpRows(rules['awards'])) {
        if (rpRows(e['when']).isNotEmpty) open.add("award:${e['id']}");
      }
    }
  }
  if (!p.openings.asMap().keys.any((i) => p.unlocked(i, {}))) {
    issue('/openings', 'No accessible first start');
  }
  for (final (i, o) in p.openings.indexed) {
    final root = '/openings/$i';
    unique(o.lines.map((b) => b.id), '$root/lines');
    if (!open.contains('opening:${o.id}')) {
      issue(root, 'Unreachable opening or cyclic prerequisite');
    }
    if (o.options['identity'] == 'roles' &&
        rpRows(o.options['roles']).isEmpty) {
      issue(root, 'No selectable identity');
    }
    if (o.lines.every((b) => b.text.trim().isEmpty)) {
      issue(root, 'Empty opening');
    }
    try {
      final d = p.resolveOpening(i);
      final run = RpRun.start(
        d.rules,
        d.panels,
        d.deck,
        initial: rpMap(o.options['initial']),
      );
      _rulesLint(d, run, root, issue);
      for (final action in rpRows(d.rules['actions'])) {
        final item = action['item'];
        if (item is String &&
            item.isNotEmpty &&
            !d.deck.tabs.expand((t) => t.items).any((it) => it.id == item)) {
          issue('$root/rules/actions/${action['id']}', 'Unknown item: $item');
        }
        if (action['narrate'] == true &&
            (rpMap(action['add']).isNotEmpty ||
                rpMap(action['set']).isNotEmpty)) {
          issue(
            '$root/rules/actions/${action['id']}',
            'Narrative attempts do not settle local changes',
            'warning',
          );
        }
      }
      for (final c in d.panels) {
        if (c.isScene) _hostLint(c.html, '$root/panels/${c.id}/html', issue);
        if (c.isScene && !SceneHtmlSanitizer.validateSceneHtml(c.html).ok) {
          issue('$root/panels/${c.id}', 'Invalid HTML');
        }
        if (c.rpFields.any((key) => !c.editableRpFields.contains(key)) ||
            (!c.pinToContext && c.rpFields.isNotEmpty)) {
          issue(
            '$root/panels/${c.id}',
            'GM cannot update all declared fields',
            'warning',
          );
        }
      }
      unique(
        d.deck.tabs.expand((t) => t.items).map((it) => it.id),
        '$root/deck',
      );
      for (final group in [
        'goals',
        'events',
        'endings',
        'actions',
        'awards',
        'schedule',
      ]) {
        final rows = rpRows(d.rules[group]);
        unique(rows.map((e) => e['id'] as String? ?? ''), '$root/rules/$group');
        for (final (j, row) in rows.indexed) {
          final path = '$root/rules/$group/$j';
          if (row['forced'] == true && rpRows(row['when']).isEmpty) {
            issue(path, 'Forced ending needs a condition');
          }
          for (final k in [
            ...rpMap(row['add']).keys,
            ...rpMap(row['set']).keys,
          ]) {
            if (!run.specs.containsKey(k)) {
              issue(path, 'No such variable: $k');
              continue;
            }
            final spec = rpMap(run.specs[k]);
            final set = rpMap(row['set']), add = rpMap(row['add']);
            if (set.containsKey(k) &&
                (!RpRun.valid(spec, set[k]) || add.containsKey(k))) {
              issue(path, 'Invalid assignment: $k');
            }
            if (add.containsKey(k) &&
                (add[k] is! num ||
                    !['number', 'item'].contains(spec['type']) ||
                    spec['type'] == 'item' && add[k] is! int)) {
              issue(path, 'Invalid increment: $k');
            }
          }
        }
      }
    } on Object catch (e) {
      issue(root, '$e');
    }
    for (final (j, b) in o.lines.indexed) {
      for (final (n, c) in [b.cues, ...b.extra].indexed) {
        final path = '$root/lines/$j/${n == 0 ? 'cues' : 'extra/${n - 1}'}';
        if (c['transition'] != null &&
            !{
              'fade',
              'black',
              'cut',
              'blackout',
              'fade_black',
              'fade-black',
            }.contains(c['transition'])) {
          issue('$path/transition', 'Unknown transition', 'warning');
        }
        if (c['blur'] != null && !{'true', 'false'}.contains(c['blur'])) {
          issue('$path/blur', 'Use true or false', 'warning');
        }
        if (c['slot'] != null && TextStageSlot.tryParse(c['slot']) == null) {
          issue('$path/slot', 'Unknown position');
        }
        if (c['style'] != null &&
            TextStageSpriteStyle.tryParse(c['style']) == null) {
          issue('$path/style', 'Unknown style');
        }
        if (c['kine'] != null &&
            TextStageBodyKine.tryParse(c['kine']) == null) {
          issue('$path/kine', 'Unknown motion');
        }
        if (c['fx'] != null && TextStageSpriteFx.tryParse(c['fx']) == null) {
          issue('$path/fx', 'Unknown effect');
        }
        if (c.containsKey('anchor') && !b.text.contains(c['anchor']!)) {
          issue('$path/anchor', 'Text anchor missing');
        }
        for (final k in [
          'vol',
          'ambVol',
          'sfxVol',
          'bgmVol',
          'scale',
          'wait',
          'fade',
        ]) {
          if (!c.containsKey(k)) continue;
          final v = double.tryParse(c[k]!);
          if (v == null ||
              !v.isFinite ||
              v < (k == 'scale' ? 0.4 : 0) ||
              v >
                  (k == 'scale'
                      ? 2.4
                      : k == 'wait' || k == 'fade'
                      ? 60000
                      : 1)) {
            issue('$path/$k', 'Outside supported range');
          }
        }
        if (c['leave'] == 'true' && c.containsKey('expr')) {
          issue(path, 'Leaving ignores expression', 'warning');
        }
      }
    }
  }
  for (final (i, e) in p.lore.indexed) {
    if (e.triggerMode == LorebookTriggerMode.keyword && e.keys.isEmpty) {
      issue('/lore/$i', 'No trigger keywords', 'warning');
    }
  }
  if (p.panels
          .where((v) => v.pinToContext)
          .fold<int>(0, (n, c) => n + c.toContextSnippet().length) >
      8000) {
    issue('/panels', 'Large recurring context', 'suggestion');
  }
  return results;
}

/// Self-contained fragments that can be applied as focused edits to a draft.
Map<String, dynamic> rpExamples(String? name) {
  const controls = <String, (String, String, String, String)>{
    'horror': (
      'SAN',
      'Signal',
      '<input id="dial" type="range" min="0" max="100">',
      'oninput',
    ),
    'romance': ('Trust', 'Meet', '<button id="dial">Talk</button>', 'onclick'),
    'detective': (
      'Clues',
      'Examine',
      '<button id="dial">Inspect clue</button> <span id="clue" hidden>The unsigned receipt</span>',
      'onclick',
    ),
    'rpg': ('HP', 'Roll', '<button id="dial">Roll 1d20</button>', 'onclick'),
    'survival': (
      'Water',
      'Travel',
      '<button id="dial">Travel</button>',
      'onclick',
    ),
    'lock': (
      'Attempts',
      'Unlock',
      '<input id="pin" maxlength="4"><button id="dial">Try</button>',
      'onclick',
    ),
    'loop': (
      'Cycle',
      'Remember',
      '<button id="dial">Read the letter</button>',
      'onclick',
    ),
    'phone': (
      'Messages',
      'Contact',
      '<button id="tab">Inbox</button><section id="inbox" hidden>One message</section><input id="pin"><button id="dial">Reply</button>',
      'onclick',
    ),
    'school': (
      'Day',
      'Attend',
      '<button id="dial">Next class</button>',
      'onclick',
    ),
    'space': (
      'Fuel',
      'Navigate',
      '<button id="dial">Orbit</button>',
      'onclick',
    ),
  };
  if (name == null) return {'examples': controls.keys.toList()};
  final example = controls[name];
  if (example == null) throw const FormatException('Unknown example');
  final (stat, verb, control, event) = example;
  final command = switch (name) {
    'horror' => 'h.setState({level:Number(d.value)})',
    'lock' =>
      'h.setState({level:h.getState().level+1});h.sendAction(document.getElementById("pin").value==="1304"?"Correct code":"Incorrect code","do")',
    'phone' => 'h.fillInput(document.getElementById("pin").value,"say")',
    'rpg' =>
      'const roll=1+Math.floor(Math.random()*20);h.fillInput("Roll 1d20: "+roll,"do")',
    'detective' =>
      'document.getElementById("clue").hidden=false;h.setState({level:1})',
    'school' => 'h.sendAction("Attend the next class","do")',
    'survival' => 'h.fillInput("Look for drinking water","do")',
    'space' => 'h.fillInput("Chart a route to the outer station","do")',
    'loop' =>
      'h.setState({level:Math.min(100,h.getState().level+1)});h.sendAction("Read the letter from the previous cycle","do")',
    _ => 'h.sendAction("$verb","do")',
  };
  final script =
      '''<div style="padding:12px"><b>$stat</b> <output id="read"></output> $control</div>
<script>const h=window.storyHost,d=document.getElementById('dial');
h.onState(s=>{document.getElementById('read').textContent=s.level; if(d.type==='range')d.value=s.level});
function lock(){d.disabled=h.isGenerating||h.isPaused;}
h.onGenerating(lock);h.onPause(lock);
const tab=document.getElementById('tab');
if(tab)tab.onclick=()=>{const view=document.getElementById('inbox');view.hidden=!view.hidden;tab.setAttribute('aria-expanded',String(!view.hidden));};
d.$event=()=>{$command};</script>''';
  return {
    'rules': {
      'states': [
        {
          'id': 'level',
          'name': stat,
          'type': name == 'survival' ? 'item' : 'number',
          'min': 0,
          'max': 100,
          'owner': 'both',
          'value': ['lock', 'detective', 'loop'].contains(name) ? 0 : 50,
        },
      ],
      'links': {
        'instrument/level': 'level',
        'meter/$stat': 'level',
        if (name == 'survival') 'deck/bottle': 'level',
      },
      if (name == 'detective')
        'goals': [
          {
            'id': 'receipt',
            'name': 'Find the receipt',
            'visibility': 'public',
            'when': [
              {'key': 'level', 'value': 1},
            ],
          },
        ],
      if (name == 'horror')
        'effects': [
          {
            'id': 'panic',
            'name': 'Panic',
            'atmosphere': TextStageBgFx.values
                .firstWhere((v) => v.wireName != 'none')
                .wireName,
            'when': [
              {'key': 'level', 'op': '<', 'value': 30},
            ],
          },
        ],
      if (name == 'school')
        'events': [
          {
            'id': 'lunch',
            'at': 720,
            'daily': true,
            'prompt': 'The lunch bell rings.',
          },
        ],
      if (name == 'survival' || name == 'space') 'clock': 'action',
      if (name == 'school') ...{'clock': 'turn', 'step': 45, 'start': 480},
      if (name == 'survival' || name == 'space')
        'actions': [
          {
            'id': 'move',
            'name': verb,
            if (name == 'survival') 'item': 'bottle',
            'when': [
              {'key': 'level', 'op': '>=', 'value': 1},
            ],
            'add': {'level': -1},
            'minutes': 30,
          },
        ],
      if (name == 'loop')
        'endings': [
          {
            'id': 'return',
            'name': 'Return',
            'guidance': 'Close the cycle after the letter is read.',
          },
        ],
    },
    if (name == 'survival')
      'deck': {
        'tabs': [
          {
            'id': 'bag',
            'title': 'Bag',
            'items': [
              {'id': 'bottle', 'name': 'Water', 'verb': 'Travel'},
            ],
          },
        ],
      },
    if (name == 'detective')
      'lore': [
        {
          'name': 'Receipt',
          'triggerMode': 'keyword',
          'keys': ['receipt'],
          'content': 'The receipt is unsigned.',
        },
      ],
    if (name == 'horror' && kTextBuiltinSfxSounds.isNotEmpty)
      'beat': {
        'text': 'The light fails.',
        'cues': {'sfx': kTextBuiltinSfxSounds.first.id, 'sfxVol': '0.4'},
      },
    'panels': [
      {
        'id': 'meter',
        'kind': 'meters',
        'title': stat,
        'meters': [
          {'label': stat, 'value': 0, 'max': 100},
        ],
        'rpFields': [stat],
      },
      {
        'id': 'instrument',
        'kind': 'scene',
        'title': verb,
        'summary': '$verb / $stat',
        'html': script,
        'sceneState': {'level': 0},
        'stateSchema': {'level': stat},
        'rpFields': ['level'],
      },
    ],
    'steps': [
      if (name == 'phone') {'selector': '#tab'},
      if (name == 'phone' || name == 'lock')
        {
          'selector': '#pin',
          'value': name == 'phone' ? 'Who is there?' : '1304',
        },
      {'selector': '#dial', if (name == 'horror') 'value': '24'},
    ],
  };
}
