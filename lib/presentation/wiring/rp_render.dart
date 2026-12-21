import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../core/nai_agent/agent_tool.dart';
import '../../data/models/rp_project.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../data/services/rp_simulation.dart';
import 'package:collection/collection.dart';
import 'rp_capture.dart';

import '../ui/kit/ui_colors.dart';
import '../ui/text_studio/scene_forge_icon.dart' show buildStudioThemeCssVars;

/// Only the isolated subtree is captured. The surrounding app and authoring
/// sidebar must never end up in the image sent to the designer.
Future<RpMap> renderRpDraft(
  BuildContext context,
  RpProject source,
  RpMap args,
  NaiAgentCancellation cancellation,
  Widget Function(RpProject, int, int, RpRun) build,
  ImageProvider Function(String) resolve,
) async {
  final sim = runRpSimulation(source, {
    ...args,
    'inspect': null,
    'steps': args['simulate'],
  });
  final play = sim.session, doc = sim.project, i = sim.opening;
  final panelId = args['panel'];
  final surface = panelId == null
      ? (args['surface'] as String? ?? 'stage')
      : 'panel';
  if (!{
        'stage',
        'player',
        'deck',
        'goals',
        'ending',
        'openings',
        'collection',
        'panel',
      }.contains(surface) ||
      surface == 'panel' && panelId == null) {
    throw const FormatException(
      'surface: use stage/player/openings/collection/deck/goals/ending, or pass panel ID',
    );
  }
  final n =
      args['beat'] as int? ??
      (surface == 'player' ? doc.openings[i].lines.length - 1 : 0);
  if (n < 0 || n >= doc.openings[i].lines.length) {
    throw FormatException(
      'beat: expected index 0..${doc.openings[i].lines.length - 1} for opening $i',
    );
  }
  final w = (args['width'] as int? ?? 1024).clamp(320, 1920).toDouble();
  final h = (args['height'] as int? ?? 640).clamp(320, 1080).toDouble();
  final steps = rpRows(args['steps']);
  final card = play.story.boardCards.where((c) => c.id == panelId).firstOrNull;
  if (panelId != null && card == null) {
    throw FormatException(
      'panel: unknown ID $panelId. Available IDs: ${play.story.boardCards.map((c) => c.id).join(", ")}',
    );
  }
  final report = <String, dynamic>{
    'surface': surface,
    'opening': i,
    'access': sim.report['access'],
    if (args['simulate'] != null) 'simulation': sim.report['steps'],
    if (card != null) 'panelKind': card.kind.name,
    if (surface == 'ending') 'reached': play.story.rp.ending.isNotEmpty,
  };
  if (card != null && card.isScene) {
    for (final (j, step) in steps.indexed) {
      if (step['selector'] is! String ||
          (step['selector'] as String).trim().isEmpty) {
        throw FormatException(
          'steps[$j].selector: provide a CSS selector for HTML interaction',
        );
      }
    }
    final live = await _scene(
      play.story,
      card,
      context.ui,
      Size(w, h),
      steps,
      cancellation,
      args['strictFields'] == true,
    );
    return {...report, ...live};
  }
  if (steps.isNotEmpty) {
    throw FormatException(
      'steps: ${panelId ?? surface} is not an HTML scene. Use simulate for state changes, or choose a scene panel for selectors.',
    );
  }
  final stage = doc.visual(doc.script(opening: i, through: n));
  final missing = <String>[];
  final files = <String>{
    for (final b in doc.backgrounds.where((b) => b.id == stage.bgId))
      b.fileName,
    for (final a in doc.actors.where(
      (a) => stage.placements.any((p) => p.entityId == a.id),
    ))
      ...a.referencedFileNames,
  };
  for (final file in files) {
    cancellation.check();
    if (!context.mounted) {
      throw const NaiAgentToolError('target_changed', 'Workshop closed');
    }
    await precacheImage(
      resolve(file),
      context,
      onError: (e, s) => missing.add(file),
    );
  }
  cancellation.check();
  if (!context.mounted) {
    throw const NaiAgentToolError('target_changed', 'Workshop closed');
  }
  final target = GlobalKey();
  final size = Size(w, h);
  final scene = surface == 'stage'
      ? build(doc, i, n, play.story.rp)
      : Builder(
          builder: (ctx) =>
              rpCaptureFrame(ctx, surface, source, sim, card, resolve, size),
        );
  final entry = OverlayEntry(
    builder: (ctx) => Positioned.fill(
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: Opacity(
            opacity: .004,
            child: FittedBox(
              child: SizedBox(
                width: w,
                height: h,
                child: RepaintBoundary(
                  key: target,
                  child: MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(size: size, disableAnimations: true),
                    child: Material(color: context.ui.card, child: scene),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Overlay.of(context).insert(entry);
  try {
    for (var frame = 0; frame < 3; frame++) {
      await WidgetsBinding.instance.endOfFrame;
      cancellation.check();
    }
    final box =
        target.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null || !box.attached) {
      throw const NaiAgentToolError('target_changed', 'Stage closed');
    }
    final overflow = <String>[];
    void visit(RenderObject object) {
      if (object is RenderParagraph && object.didExceedMaxLines) {
        overflow.add(
          object.text.toPlainText().substring(
            0,
            object.text.toPlainText().length.clamp(0, 80),
          ),
        );
      }
      object.visitChildren(visit);
    }

    box.visitChildren(visit);
    final img = await box.toImage();
    try {
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) {
        throw const NaiAgentToolError('capture', 'Empty capture');
      }
      return {
        ...report,
        'width': img.width,
        'height': img.height,
        'missing': missing,
        'truncated': overflow,
        'positions': stage.placements.map((p) => p.toJson()).toList(),
        'png': base64Encode(png.buffer.asUint8List()),
      };
    } finally {
      img.dispose();
    }
  } finally {
    entry.remove();
    entry.dispose();
  }
}

Future<RpMap> _scene(
  TextStory story,
  TextStoryBoardCard card,
  UiColors colors,
  Size size,
  List<RpMap> steps,
  NaiAgentCancellation cancel,
  bool strict, [
  Size? adjusted,
]) async {
  if (!Platform.isWindows) {
    throw const NaiAgentToolError('platform', 'WebView2 is required');
  }
  final checked = SceneHtmlSanitizer.validateSceneHtml(card.html);
  if (!checked.ok) {
    throw const NaiAgentToolError('invalid_html', 'Unsafe scene');
  }
  final html = SceneHtmlSanitizer.buildSandboxedSceneDocument(
    html: checked.sanitizedHtml,
    initialState: card.sceneState,
    cssVars: buildStudioThemeCssVars(colors),
    dark: colors.dark,
    generating: false,
    paused: false,
    diagnostics: true,
  );
  final ready = Completer<InAppWebViewController>();
  int batchStart = 0;
  bool flooded = false;
  final messages = <dynamic>[];
  final web = HeadlessInAppWebView(
    initialSize: adjusted ?? size,
    initialData: InAppWebViewInitialData(
      data: html,
      baseUrl: WebUri('about:blank'),
    ),
    initialSettings: InAppWebViewSettings(
      allowFileAccess: false,
      allowContentAccess: false,
      allowUniversalAccessFromFileURLs: false,
      allowFileAccessFromFileURLs: false,
      javaScriptCanOpenWindowsAutomatically: false,
    ),
    shouldOverrideUrlLoading: (_, _) async => NavigationActionPolicy.CANCEL,
    onWebViewCreated: (v) => v.addJavaScriptHandler(
      handlerName: 'storyHost',
      callback: (List<dynamic> args) {
        if (args.isNotEmpty) {
          if (messages.length - batchStart < 256) {
            messages.add(args.first);
          } else {
            flooded = true;
          }
        }
      },
    ),
    onLoadStop: (v, _) async {
      if (!ready.isCompleted) ready.complete(v);
    },
  );
  try {
    await web.run();
    final view = await ready.future.timeout(const Duration(seconds: 10));
    cancel.check();
    // The Windows plugin creates a framed native host. Its initialSize is
    // the outer window. Calibrate once before any action, at this monitor's DPI.
    final dimensions = await view.callAsyncJavaScript(
      functionBody:
          'return {w:innerWidth,h:innerHeight,scale:devicePixelRatio};',
    );
    final rect = rpMap(dimensions?.value);
    final width = rect['w'] as num?, height = rect['h'] as num?;
    if (width == null || height == null || width <= 0 || height <= 0) {
      throw const NaiAgentToolError(
        'viewport',
        'WebView2 did not report a viewport',
      );
    }
    if (adjusted == null && (width != size.width || height != size.height)) {
      final scale = (rect['scale'] as num? ?? 1).clamp(0.5, 4);
      final target = Size(
        (size.width + (size.width - width) * scale).roundToDouble(),
        (size.height + (size.height - height) * scale).roundToDouble(),
      );
      cancel.check();
      return await _scene(
        story,
        card,
        colors,
        size,
        steps,
        cancel,
        strict,
        target,
      );
    }
    final findings = <RpMap>[], out = <RpMap>[];

    Future<RpMap> evaluate(String body) async {
      cancel.check();
      final result = await view
          .callAsyncJavaScript(functionBody: body)
          .timeout(const Duration(seconds: 4));
      if (result?.value is! Map) {
        throw NaiAgentToolError('interaction', '${result?.error}');
      }
      return rpMap(result!.value);
    }

    var working = story;
    int consumed = 0;
    RpMap authoritative() =>
        working.boardCards.firstWhere((e) => e.id == card.id).sceneState;
    Future<void> settle(bool locked, int index) async {
      final pending = messages.skip(consumed).toList();
      consumed = messages.length;
      batchStart = consumed;
      final sent = <String>{};
      var revert = false;
      for (final event in pending) {
        final message = rpMap(event);
        if (locked) {
          findings.add({'kind': 'lockedWrite', 'step': index});
          revert = true;
          continue;
        }
        final wire = jsonEncode(message);
        if (!sent.add(wire)) {
          findings.add({
            'kind': 'duplicate',
            'step': index,
            'type': message['type'],
          });
        }
        if (message['type'] != 'set_state') continue;
        try {
          final local = rpLocalFields(story, card.id, rpMap(message['patch']));
          if (local.isNotEmpty) {
            if (strict) {
              throw FormatException('patch: undeclared local fields $local');
            }
            findings.add({
              'kind': 'localFields',
              'step': index,
              'severity': 'warning',
              'detail': local.join(', '),
            });
          }
          working = working.rp.scenePatch(
            working,
            card.id,
            rpMap(message['patch']),
          );
        } on Object catch (e) {
          revert = true;
          findings.add({
            'kind': 'rejected',
            'step': index,
            'detail': e.toString(),
          });
        }
      }
      if (revert) {
        await evaluate(
          'window.__storyHostPushState(${jsonEncode(authoritative())}); return {};',
        );
      }
    }

    await settle(false, 0);
    for (final (i, s) in steps.indexed) {
      final phase = s['phase'] ?? 'ready';
      if (!const {'ready', 'paused', 'generating'}.contains(phase) ||
          s['selector'] is! String) {
        throw const NaiAgentToolError(
          'invalid_args',
          'Expected a selector and phase',
        );
      }
      final locked = phase != 'ready';
      final before = consumed;
      final event = await evaluate('''
        const s=${jsonEncode(s)};
        window.__storyHostPushPaused(s.phase==='paused');
        window.__storyHostPushGenerating(s.phase==='generating');
        await new Promise(r=>setTimeout(r,30));
        const el=document.querySelector(s.selector);
        if(!el)return {issue:"missing"};
        const r=el.getBoundingClientRect();
        const center=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2);
        const rect=r.toJSON(), disabled=!!el.disabled;
        const initial=window.storyHost.getState();
        if(!r.width||!r.height||!center||!el.contains(center))return {issue:"obscured",rect};
        if(disabled)return {issue:"disabled",rect,disabled,initial};
        const text=document.body.innerHTML,old=el.value;
        if(s.value==null)el.click();
        else{el.value=s.value;for(const e of ['input','change'])el.dispatchEvent(new Event(e,{bubbles:true}));}
        await new Promise(r=>setTimeout(r,120));
        return {rect,initial,value:el.value,disabled,domChanged:document.body.innerHTML!==text||el.value!==old};
      ''');
      await settle(locked, i + 1);
      final problem = event['issue'];
      final state = authoritative();
      if (problem != null && !(locked && problem == 'disabled')) {
        findings.add({
          'kind': problem,
          'step': i + 1,
          'selector': s['selector'],
        });
      } else if (!locked &&
          problem == null &&
          event['domChanged'] != true &&
          before == consumed &&
          const DeepCollectionEquality().equals(state, event['initial'])) {
        findings.add({
          'kind': 'noResponse',
          'step': i + 1,
          'selector': s['selector'],
          'severity': 'warning',
        });
      }
      out.add({
        'selector': s['selector'],
        'phase': phase,
        ...event,
        'state': state,
        'messages': consumed - before,
      });
    }
    final summary = await evaluate('''
      await new Promise(r=>setTimeout(r,100));
      const broken=[...document.images].filter(e=>!e.complete||!e.naturalWidth).map(e=>e.id||'img');
      const badFonts=document.fonts?[...document.fonts].filter(e=>e.status==='error').map(e=>e.family):[];
      const overflow=Math.max(document.documentElement.scrollWidth,document.body.scrollWidth)>innerWidth+1||Math.max(document.documentElement.scrollHeight,document.body.scrollHeight)>innerHeight+1;
      return {overflow,broken,badFonts,errors:window.__rpLog||[],state:window.storyHost.getState()};
    ''');
    await settle(
      steps.isNotEmpty && (steps.last['phase'] ?? 'ready') != 'ready',
      steps.length,
    );
    summary['state'] = (await evaluate(
      'return {state:window.storyHost.getState()};',
    ))['state'];
    findings.addAll(rpRows(summary['errors']));
    if (summary['overflow'] == true) {
      findings.add({'kind': 'overflow', 'severity': 'warning'});
    }
    for (final name in [
      ...rpStrings(summary['broken']),
      ...rpStrings(summary['badFonts']),
    ]) {
      findings.add({'kind': 'resource', 'detail': name});
    }
    if (flooded) findings.add({'kind': 'messageLimit'});
    if (!const DeepCollectionEquality().equals(
      summary['state'],
      authoritative(),
    )) {
      findings.add({'kind': 'stateMismatch'});
    }
    cancel.check();
    final png = await view.takeScreenshot();
    return {
      'steps': out,
      'state': authoritative(),
      'values': working.rp.values,
      'overflow': summary['overflow'],
      'diagnostics': findings,
      'ok': !findings.any((e) => e['severity'] != 'warning'),
      'viewport': rect,
      'requested': {'w': size.width, 'h': size.height},
      'messages': messages,
      if (png != null) 'png': base64Encode(png),
    };
  } finally {
    await web.dispose();
  }
}
