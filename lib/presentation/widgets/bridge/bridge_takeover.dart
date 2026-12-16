import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/nai_agent/external_session.dart';
import '../../../core/utils/app_bundle_paths.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../providers/krita/krita_bridge_notifier.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../common/app_toast.dart';

class BridgeClientBundle {
  const BridgeClientBundle(this.path, {required this.available});
  final String path;
  final bool available;
}

String _executable(String name) => Platform.isWindows ? '$name.exe' : name;

({String node, String script}) _adapter(String client) {
  final dir = p.join(p.dirname(client), 'nai-agent');
  return (
    node: p.join(dir, _executable('node')),
    script: p.join(dir, 'external-mcp.mjs'),
  );
}

final bridgeClientBundleProvider = FutureProvider<BridgeClientBundle>((
  ref,
) async {
  final path = p.join(
    AppBundlePaths.toolsDirectory,
    _executable('studio-bridge'),
  );
  final adapter = _adapter(path);
  return BridgeClientBundle(
    path,
    available:
        await File(adapter.node).exists() &&
        await File(adapter.script).exists(),
  );
});

String bridgeTakeoverGuide(
  AppLocalizations l,
  String clientPath, {
  String? workspaceId,
  ExternalProject? project,
  String contextText = '',
}) {
  final adapter = _adapter(clientPath);
  final command = [
    '"${adapter.node}" "${adapter.script}"',
    if (project != null) '--target ${project.argument}',
    if (project == null && workspaceId != null) '--workspace "$workspaceId"',
  ].join(' ');
  if (project == studioTarget) {
    return l.bridge_studioGuide(
      p.join(p.dirname(adapter.script), 'studio', 'AGENTS.md'),
      command,
    );
  }
  final (first, instructions) = switch (project?.scope) {
    'writing' => ('novel_status', contextText),
    'game' => ('game_read', l.bridge_gameGuide(contextText)),
    _ => ('studio_context', l.bridge_guide(clientPath)),
  };
  return '${l.bridge_start(command, first)}\n\n$instructions';
}

Future<void> copyBridgeTakeover(
  BuildContext context,
  WidgetRef ref, {
  ExternalProject? project,
  String contextText = '',
}) async {
  final l = context.l10n;
  final store = ref.read(naiAgentWorkspaceStoreProvider);
  final bundle = await ref.read(bridgeClientBundleProvider.future);
  final settings = await store.readSettings();
  if (!context.mounted) return;
  final bridge = ref.read(kritaBridgeNotifierProvider);
  final warning = !bundle.available
      ? l.bridge_clientMissing
      : !settings.studioMcpEnabled
      ? l.bridge_toolsOff
      : null;
  if (warning != null) {
    AppToast.warning(context, warning);
    return;
  }
  final text = bridgeTakeoverGuide(
    l,
    bundle.path,
    project: project,
    workspaceId: settings.selectedWorkspaceId,
    contextText: contextText,
  );
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  if (bridge.agentEnabled && bridge.isActive) {
    AppToast.success(context, l.bridge_copied);
  } else {
    AppToast.info(context, l.bridge_offCopied);
  }
}
