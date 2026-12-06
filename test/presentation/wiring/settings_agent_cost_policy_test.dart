import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_cost_policy.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';

final policy = Provider<bool Function(int)>(
  (ref) =>
      (cost) => naiAgentCanAutoApproveCost(ref, cost),
);

void main() {
  test(
    'generation and cloud image actions never auto-approve under any permission mode or cost',
    () {
      final container = ProviderContainer(
        overrides: [
          naiAgentUiPreferencesProvider.overrideWith(
            (ref) => NaiAgentUiPreferences(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final canSkip = container.read(policy);
      expect(canSkip(0), isFalse);
      expect(container.exists(naiAgentUiPreferencesProvider), isFalse);
      final preferences = container.read(naiAgentUiPreferencesProvider);
      for (final mode in ['auto', 'ask', 'readonly', 'bypass']) {
        for (final skipPaid in [false, true]) {
          preferences.replace(
            AgentSettings(permissionMode: mode, skipPaidConfirmation: skipPaid),
          );
          for (final cost in [-1, 0, 5]) {
            expect(
              canSkip(cost),
              isFalse,
              reason: '$mode / $skipPaid / $cost',
            );
          }
        }
      }
      expect(container.exists(naiAgentControllerProvider), isFalse);
    },
  );

  test(
    'legacy skipPaidConfirmation JSON loads safely, is removed from SettingKey, and never grants auto-approval',
    () async {
      expect(
        SettingKey.values.map((key) => key.name),
        isNot(contains('agentSkipPaidConfirmation')),
      );
      final root = await Directory.systemTemp.createTemp('agent-cost-policy-');
      final store = AgentWorkspaceStore(root);
      final container = ProviderContainer(
        overrides: [
          naiAgentWorkspaceStoreProvider.overrideWithValue(store),
          naiAgentUiPreferencesProvider.overrideWith(
            (ref) => NaiAgentUiPreferences(),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await root.delete(recursive: true);
      });
      expect(const AgentSettings().skipPaidConfirmation, isFalse);
      expect(AgentSettings.fromJson({}).skipPaidConfirmation, isFalse);
      expect(
        AgentSettings.fromJson({
          'skipPaidConfirmation': 'true',
        }).skipPaidConfirmation,
        isFalse,
      );
      await store.patchSettings({
        'permissionMode': 'bypass',
        'skipPaidConfirmation': true,
        'globalInstructions': 'keep me',
      });
      final preferences = container.read(naiAgentUiPreferencesProvider);
      await preferences.load(store);
      expect(preferences.settings.permissionMode, 'bypass');
      expect(preferences.settings.skipPaidConfirmation, isTrue);
      expect(preferences.settings.globalInstructions, 'keep me');
      final canSkip = container.read(policy);
      expect(canSkip(0), isFalse);
      expect(canSkip(5), isFalse);
      expect(container.exists(naiAgentControllerProvider), isFalse);
    },
  );
}
