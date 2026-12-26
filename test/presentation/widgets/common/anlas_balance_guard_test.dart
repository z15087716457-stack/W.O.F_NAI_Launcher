import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/utils/asset_protection_guard.dart';

class _Balance extends SubscriptionNotifier {
  _Balance(this.refreshedBalance, {this.unknown = false});
  final int? refreshedBalance;
  final bool unknown;
  int refreshes = 0;

  SubscriptionState _balance(int balance) => SubscriptionState.loaded(
    UserSubscription(
      tier: 2,
      active: true,
      trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: balance),
    ),
  );

  @override
  SubscriptionState build() =>
      unknown ? const SubscriptionState.initial() : _balance(2);

  @override
  Future<bool> refreshBalance() async {
    refreshes++;
    if (refreshedBalance == null) return false;
    state = _balance(refreshedBalance!);
    return true;
  }
}

void main() {
  for (final (unknown, balance, price) in [
    (false, 2, 12),
    (false, 100, 12),
    (true, 0, 12),
    (true, 100, 12),
    (true, null, 12),
    (true, null, 0),
  ]) {
    testWidgets(
      'official balance check initialUnknown=$unknown after=$balance cost=$price',
      (t) async {
        final subscription = _Balance(balance, unknown: unknown);
        bool? allowed;
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              subscriptionNotifierProvider.overrideWith(() => subscription),
            ],
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    ref.watch(subscriptionNotifierProvider);
                    return TextButton(
                      onPressed: () async {
                        allowed =
                            await AssetProtectionGuard.confirmHighAnlasCost(
                              context: context,
                              ref: ref,
                              cost: price,
                            );
                      },
                      child: const Text('Submit'),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Submit'));
        await t.pumpAndSettle();
        expect(subscription.refreshes, price == 0 ? 0 : 1);
        expect(allowed, price == 0 || (balance != null && balance >= price));
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
