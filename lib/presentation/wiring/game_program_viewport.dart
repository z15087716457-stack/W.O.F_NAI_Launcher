import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../core/nai_agent/agent_tool.dart';
import '../../data/models/game_project.dart';
import '../../data/services/work_library_service.dart';
import '../providers/work_library_provider.dart';
import '../ui/game_workshop/program_surface.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_text.dart';

final programSurfaceProvider = Provider<ProgramSurface>(
  (ref) =>
      ({
        required script,
        required settings,
        required state,
        required commit,
        chooseArtwork,
        trial,
      }) => _Viewport(
        script: script,
        settings: settings,
        state: state,
        commit: commit,
        chooseArtwork: chooseArtwork,
        trial: trial,
        picture: (id) async {
          final file = ref.read(workLibraryProvider).artwork(id);
          if (!await file.exists()) return null;
          return 'data:image/jpeg;base64,${base64Encode(await file.readAsBytes())}';
        },
      ),
);

Future<GameProject?> programFile(
  BuildContext context, [
  GameProject? export,
]) async {
  final l = context.l10n;
  try {
    if (export == null) {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      final path = result?.files.single.path;
      if (path != null) {
        return GameProgram.fromSource(await File(path).readAsString());
      }
    } else {
      final source = GameProgram.source(export);
      final path = await FilePicker.platform.saveFile(
        fileName: 'project.wof.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (path != null) await File(path).writeAsString(source, flush: true);
    }
    return null;
  } on Exception catch (error) {
    if (error is! FormatException &&
        error is! FileSystemException &&
        error is! PlatformException) {
      rethrow;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l.gwPageFileError)));
    }
    return null;
  }
}

InAppWebViewSettings _settings() => InAppWebViewSettings(
  // flutter_inappwebview_windows 0.6.0 initializes WebView2 with a transparent
  // backdrop only when this flag is false. True flashes white before first paint.
  transparentBackground: false,
  disableContextMenu: true,
  allowFileAccess: false,
  allowContentAccess: false,
  allowUniversalAccessFromFileURLs: false,
  allowFileAccessFromFileURLs: false,
);

/// The designer runs the same frame and finds actual enabled controls. The
/// only bridge on the offscreen instance returns a trace, never a save.
Future<ProgramState> rehearseGameProgram(
  GameProgram program,
  List<ProgramState> steps,
  NaiAgentCancellation cancellation,
) async {
  if (!Platform.isWindows) {
    throw const NaiAgentToolError('platform', 'Custom pages need Windows');
  }
  final document = await rootBundle.loadString(
    'assets/data/workshop_host.html',
  );
  cancellation.check();
  final payload = jsonEncode({
    'script': program.player,
    'settings': program.settings,
    'state': program.initial,
    'steps': steps,
    'view': program.initialView,
    'record': true,
    'dark': true,
    'messages': {
      'invalid': 'script or page invalid',
      'timeout': 'script timeout',
    },
  });
  final result = Completer<ProgramState>();
  final web = HeadlessInAppWebView(
    initialSize: const Size(1024, 720),
    initialData: InAppWebViewInitialData(
      data: document,
      baseUrl: WebUri('about:blank'),
    ),
    initialSettings: _settings(),
    // Finish the JS call before tearing down the native view. Disposing from
    // a Windows bridge callback would destroy its pending reply channel.
    onLoadStop: (view, _) async {
      final response = await view.callAsyncJavaScript(
        functionBody: 'return await window.workshop.rehearse($payload);',
      );
      if (result.isCompleted) return;
      if (response?.value case final ProgramState trace) {
        result.complete(trace);
      } else {
        result.completeError(
          const NaiAgentToolError('trial', 'Could not read rehearsal result'),
        );
      }
    },
    shouldOverrideUrlLoading: (_, _) async => NavigationActionPolicy.CANCEL,
  );
  try {
    await web.run();
    final trace =
        await Future.any<ProgramState>([
          result.future,
          cancellation.whenCancelled.then((_) {
            cancellation.check();
            return {};
          }),
        ]).timeout(
          Duration(seconds: 10 + steps.length * 2),
          onTimeout: () => throw const NaiAgentToolError(
            'timeout',
            'Playtest did not finish',
          ),
        );
    return trace;
  } finally {
    await web.dispose();
  }
}

class _Viewport extends StatefulWidget {
  const _Viewport({
    required this.script,
    required this.settings,
    required this.state,
    required this.commit,
    required this.chooseArtwork,
    required this.trial,
    required this.picture,
  });
  final String script;
  final ProgramState settings, state;
  final bool Function(ProgramChange) commit;
  final Future<String?> Function()? chooseArtwork;
  final TrialPage? trial;
  final Future<String?> Function(String) picture;
  @override
  State<_Viewport> createState() => _ViewportState();
}

Rect _bounds(List<num> a) => Rect.fromLTRB(
  a[0].toDouble(),
  a[1].toDouble(),
  a[2].toDouble(),
  a[3].toDouble(),
);

class _ViewportState extends State<_Viewport> {
  late final document = DefaultAssetBundle.of(
    context,
  ).loadString('assets/data/workshop_host.html');
  InAppWebViewController? active;
  bool opened = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    Widget message(String text) => Center(
      child: Text(text, style: UiText.sans(14, color: c.muted)),
    );
    if (!Platform.isWindows) return message(l.gwPagePlatform);
    return FutureBuilder<String>(
      future: document,
      builder: (_, snapshot) {
        if (snapshot.hasError) return message(l.gwPageFailed);
        if (!snapshot.hasData) return message('…');
        return InAppWebView(
          key: ValueKey((widget.script, c.dark)),
          initialData: InAppWebViewInitialData(
            data: snapshot.requireData,
            mimeType: 'text/html',
            encoding: 'utf-8',
            baseUrl: WebUri('about:blank'),
          ),
          initialSettings: _settings(),
          onWebViewCreated: (view) {
            active = view;
            opened = false;
            view.addJavaScriptHandler(
              handlerName: 'workshop',
              callback: (args) async {
                if (!mounted ||
                    active != view ||
                    args.length != 1 ||
                    args.single is! String) {
                  return false;
                }
                final data = jsonDecode(args.single as String);
                if (widget.trial case final trial?) {
                  if (data case {'targets': final List targets}) {
                    trial.targets([
                      for (final target in targets)
                        (
                          id: target['id'] as String,
                          rect: _bounds((target['rect'] as List).cast<num>()),
                        ),
                    ]);
                    return true;
                  }
                  if (data case {
                    'action': final ProgramState action,
                    'view': final ProgramState local,
                  }) {
                    return trial.act(
                      action,
                      local,
                      data['state'] == null
                          ? null
                          : (
                              label: data['label'] as String,
                              state: data['state'] as ProgramState,
                            ),
                    );
                  }
                  return false;
                }
                if (data == 'pickArtwork' && widget.chooseArtwork != null) {
                  final id = await widget.chooseArtwork!();
                  if (id == null || !mounted || active != view) return false;
                  final src = await widget.picture(id);
                  return src == null ? false : {'id': 'art:$id', 'src': src};
                }
                if (data case {
                  'state': final ProgramState state,
                  'label': final String label,
                } when label.trim().isNotEmpty) {
                  return widget.commit((label: label, state: state));
                }
                return false;
              },
            );
          },
          onLoadStop: (view, _) async {
            // Windows wraps the same platform controller separately for load events.
            if (!mounted || active?.platform != view.platform || opened) return;
            opened = true;
            final pictures = <String, String>{};
            for (final id in GameProgram.pictures([
              widget.settings,
              widget.state,
            ]).toSet()) {
              final src = await widget.picture(id);
              if (!mounted || active?.platform != view.platform) return;
              if (src != null) pictures['art:$id'] = src;
            }
            final payload = jsonEncode({
              'pictures': pictures,
              if (widget.trial case final trial?) ...{
                'record': true,
                'view': trial.view,
              },
              'authoring': widget.chooseArtwork != null,
              'script': widget.script,
              'settings': widget.settings,
              'state': widget.state,
              'dark': c.dark,
              'messages': {
                'invalid': l.gwPageFailed,
                'timeout': l.gwPageTimeout,
                'rejected': l.gwPageRejected,
              },
            });
            await view.evaluateJavascript(
              source: 'window.workshop.open($payload)',
            );
          },
          shouldOverrideUrlLoading: (_, _) async =>
              NavigationActionPolicy.CANCEL,
        );
      },
    );
  }
}
