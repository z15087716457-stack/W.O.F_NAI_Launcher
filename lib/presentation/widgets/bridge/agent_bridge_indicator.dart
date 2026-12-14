import 'dart:math' as math;
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/krita/bridge_session.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../providers/krita/krita_bridge_notifier.dart';
import '../../providers/krita/bridge_agent_feedback.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/settings_navigation_provider.dart';
import '../../router/app_router.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_lib_controls.dart';
import '../../ui/kit/ui_studio_dialog.dart';
import '../../ui/kit/ui_text.dart';
import 'bridge_link_icon.dart';
import 'bridge_takeover.dart';

export 'bridge_takeover.dart';

String bridgeOperationLabel(AppLocalizations l, String operation) =>
    switch (operation) {
      'get_params' => l.bridge_read,
      'set_params' => l.bridge_write,
      'quote' => l.bridge_quote,
      'generate' || 'inpaint' || 'img2img' => l.bridge_generate,
      'cancel' => l.bridge_cancel,
      _ => l.bridge_ready,
    };

String bridgeActivityLabel(AppLocalizations l, BridgeActivity activity) {
  final action = l.bridge_activity(
    activity.client.name,
    bridgeOperationLabel(l, activity.operation),
  );
  if (activity.status == BridgeActivityStatus.disconnected) {
    return '$action · ${l.bridge_interrupted}';
  }
  if (activity.status == BridgeActivityStatus.failed) {
    final reason = switch (activity.errorCode) {
      'conflict' => l.bridge_conflict,
      'busy' => l.bridge_busy,
      'timeout' => l.bridge_timeout,
      _ => l.bridge_failed,
    };
    return '$action · $reason';
  }
  return action;
}

String bridgeAgentStatus(
  AppLocalizations l,
  KritaBridgeState state,
  BridgeAgentFeedback feedback,
) => !state.agentEnabled
    ? '${l.bridge_agent} · ${l.set_brOff}'
    : switch (feedback.phase) {
        BridgeAgentPhase.synced => l.bridge_synced,
        BridgeAgentPhase.changed => l.bridge_changed,
        BridgeAgentPhase.working || BridgeAgentPhase.failed =>
          feedback.activity == null
              ? l.bridge_ready
              : bridgeActivityLabel(l, feedback.activity!),
        BridgeAgentPhase.waiting =>
          state.session.agents.isEmpty ? l.bridge_waiting : l.bridge_ready,
      };

class AgentBridgeIndicator extends ConsumerWidget {
  const AgentBridgeIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(kritaBridgeNotifierProvider);
    final feedback = ref.watch(bridgeAgentFeedbackProvider);
    final scheme = Theme.of(context).colorScheme;
    final color = switch (feedback.phase) {
      BridgeAgentPhase.working => scheme.primary,
      BridgeAgentPhase.synced =>
        Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF63D79C)
            : const Color(0xFF17965F),
      BridgeAgentPhase.failed => Colors.orange,
      _ => scheme.onSurfaceVariant.withValues(alpha: 0.55),
    };
    final label = bridgeAgentStatus(context.l10n, state, feedback);
    return Padding(
      padding: const EdgeInsets.only(left: 3),
      child: Tooltip(
        message: label,
        verticalOffset: 18,
        child: IconButton(
          key: const Key('agent-bridge-indicator'),
          tooltip: null,
          icon: Semantics(
            label: label,
            child: Transform.translate(
              offset: const Offset(0, 1),
              child: BridgeLinkIcon(
                color: color,
                working: feedback.phase == BridgeAgentPhase.working,
              ),
            ),
          ),
          style: IconButton.styleFrom(
            minimumSize: const Size(24, 24),
            maximumSize: const Size(24, 24),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            overlayColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
          ),
          onPressed: () => openPanel(context, ref),
        ),
      ),
    );
  }

  static Future<void> openPanel(
    BuildContext context,
    WidgetRef ref, {
    Rect? anchorRect,
  }) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final anchor = anchorRect == null
        ? box.localToGlobal(Offset.zero, ancestor: overlay) & box.size
        : Rect.fromPoints(
            overlay.globalToLocal(anchorRect.topLeft),
            overlay.globalToLocal(anchorRect.bottomRight),
          );
    await showMenu<void>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(anchor.left, anchor.bottom + 3, anchor.width, 0),
        Offset.zero & overlay.size,
      ),
      constraints: BoxConstraints(
        minWidth: math.min(300, overlay.size.width - 24),
        maxWidth: math.min(340, overlay.size.width - 24),
      ),
      color: context.ui.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      menuPadding: EdgeInsets.zero,
      items: [
        _BridgePanelEntry(
          onSettings: () {
            Navigator.of(context).pop();
            ref.read(settingsBridgeOpenRequestProvider.notifier).state++;
            context.go('${AppRoutes.settings}?section=integrations&bridge=1');
          },
        ),
      ],
    );
  }
}

class _BridgePanelEntry extends PopupMenuEntry<void> {
  const _BridgePanelEntry({required this.onSettings});
  final VoidCallback onSettings;
  @override
  double get height => 300;
  @override
  bool represents(void value) => false;
  @override
  State<_BridgePanelEntry> createState() => _BridgePanelEntryState();
}

class _BridgePanelEntryState extends State<_BridgePanelEntry> {
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: math.min(460, MediaQuery.sizeOf(context).height - 32),
    ),
    child: SingleChildScrollView(
      child: BridgeAgentPanel(onSettings: widget.onSettings),
    ),
  );
}

class BridgeAgentPanel extends ConsumerWidget {
  const BridgeAgentPanel({super.key, this.onSettings});
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.ui;
    final state = ref.watch(kritaBridgeNotifierProvider);
    final feedback = ref.watch(bridgeAgentFeedbackProvider);
    final bundle = ref.watch(bridgeClientBundleProvider).asData?.value;
    final activities = state.session.activities
        .where((a) => a.client.isAgent)
        .take(5)
        .toList();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            spacing: 10,
            children: [
              Text(
                l.bridge_agent,
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
              Expanded(
                child: Text(
                  state.agentEnabled
                      ? bridgeAgentStatus(l, state, feedback)
                      : l.set_brOff,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11.5, color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            state.session.agents.isNotEmpty
                ? l.bridge_clients(state.session.agents.length)
                : l.bridge_agentHint,
            style: UiText.sans(12, color: c.muted, height: 1.45),
          ),
          const SizedBox(height: 13),
          UiBtn(
            key: const Key('bridge-copy-guide'),
            expand: true,
            onTap: bundle?.available == true
                ? () => copyBridgeTakeover(context, ref)
                : null,
            children: [const UiGlyph(UiGlyphs.copy), Text(l.bridge_copyGuide)],
          ),
          if (bundle != null && !bundle.available)
            Text(
              l.bridge_clientMissing,
              style: UiText.sans(12, color: c.muted),
            ),
          const SizedBox(height: 5),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 4,
            children: [
              if (bundle?.available == true)
                UiBtn(
                  size: UiBtnSize.small,
                  tone: UiBtnTone.ghost,
                  onTap: () => showStudioDialog<void>(
                    context: context,
                    builder: (ctx) => StudioDialogFrame(
                      width: 580,
                      title: l.bridge_copyGuide,
                      glyph: UiGlyphs.link,
                      body: SingleChildScrollView(
                        child: SelectableText(
                          bridgeTakeoverGuide(
                            l,
                            bundle!.path,
                            workspaceId: ref
                                .read(naiAgentUiPreferencesProvider)
                                .settings
                                .selectedWorkspaceId,
                          ),
                          style: UiText.mono(
                            12,
                            color: ctx.ui.ink,
                            height: 1.55,
                          ),
                        ),
                      ),
                      actions: [
                        StudioDialogBtn(
                          label: l.common_close,
                          tone: StudioDialogBtnTone.primary,
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                  children: [Text(l.bridge_showGuide)],
                ),
              if (onSettings != null)
                UiBtn(
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: onSettings,
                  children: [Text(l.bridge_settings)],
                ),
            ],
          ),
          if (activities.isNotEmpty) ...[
            Divider(height: 18, color: c.line),
            Text(l.bridge_recent, style: UiText.sans(12, color: c.muted)),
            const SizedBox(height: 6),
          ],
          for (final a in activities)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      bridgeActivityLabel(l, a),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12, color: c.ink),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    TimeOfDay.fromDateTime(a.at.toLocal()).format(context),
                    style: UiText.mono(11, color: c.faint),
                  ),
                ],
              ),
            ),
          if (state.session.agents.isNotEmpty)
            UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              key: const Key('bridge-disconnect-agents'),
              onTap: () => ref
                  .read(kritaBridgeNotifierProvider.notifier)
                  .disconnectAgents(),
              children: [Text(l.bridge_disconnect)],
            ),
        ],
      ),
    );
  }
}
