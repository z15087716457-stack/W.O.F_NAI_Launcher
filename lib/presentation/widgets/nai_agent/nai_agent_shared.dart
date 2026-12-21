import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/utils/localization_extension.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/nai_agent/nai_agent_chatgpt_provider.dart';
import '../../router/app_router.dart';
import '../../ui/kit/ui_anchored_menu.dart';
import '../../ui/kit/ui_menu.dart';
import '../common/app_toast.dart';

// Shared by the legacy settings sections and the generation host. The sidebar
// itself is provider-free and uses AgentActions through AgentWiring.
Future<void> agentUiAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) AppToast.error(context, context.l10n.naiAgent_error);
  }
}

/// Retained for the legacy settings section, not the sidebar composer.
class NaiAgentModelPicker extends ConsumerWidget {
  const NaiAgentModelPicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(naiAgentControllerProvider);
    final config = ref.watch(promptAssistantConfigProvider);
    final chatGpt = ref.watch(naiAgentChatGptProvider);
    final model = config.models
        .where(
          (m) =>
              m.providerId == c.settings.providerId &&
              m.name == c.settings.modelId,
        )
        .firstOrNull;
    final chatGptModel = c.settings.providerId == chatGptAgentProviderId
        ? chatGpt.models.where((m) => m.id == c.settings.modelId).firstOrNull
        : null;
    return UiAnchoredMenu(
      width: 320,
      maxHeight: 460,
      monochrome: true,
      items: [
        for (final p in config.providers.where((p) => p.enabled))
          for (final m in config.models.where(
            (m) =>
                m.providerId == p.id &&
                !m.isPlaceholder &&
                m.supportsTools != false,
          ))
            UiMenuItem(
              label: '${p.name} · ${m.displayName}',
              checked:
                  p.id == c.settings.providerId && m.name == c.settings.modelId,
              onTap: () => agentUiAction(
                context,
                () => c.updateSettings({'providerId': p.id, 'modelId': m.name}),
              ),
            ),
        for (final m in chatGpt.models)
          UiMenuItem(
            label: '$chatGptAgentProviderName · ${m.name}',
            checked:
                c.settings.providerId == chatGptAgentProviderId &&
                m.id == c.settings.modelId,
            onTap: () => agentUiAction(
              context,
              () => c.updateSettings({
                'providerId': chatGptAgentProviderId,
                'modelId': m.id,
              }),
            ),
          ),
        UiMenuItem(
          divider: true,
          label: context.l10n.ag_modelSettings,
          onTap: () => context.go('${AppRoutes.settings}?section=models'),
        ),
      ],
      trigger: (open) => Tooltip(
        message: context.l10n.naiAgent_chooseModel,
        child: InkWell(
          onTap: open,
          borderRadius: BorderRadius.circular(5),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    chatGptModel?.name ??
                        model?.displayName ??
                        context.l10n.naiAgent_chooseModel,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, size: 15),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
