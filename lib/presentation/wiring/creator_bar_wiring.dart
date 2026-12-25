import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/cost_estimate_provider.dart';
import '../ui/gen/creator_bar.dart';
import 'generation_backend.dart';
import 'generation_operations.dart';

class CreatorBarWiring extends ConsumerWidget {
  const CreatorBarWiring({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quote = ref.watch(estimatedCostForBatchSizeProvider(1));
    return CreatorBar(
      unitCost: quote,
      open: (settings, alive) {
        final ops = GenerationOperations(ref, context, alive);
        return ops.backend.openSeries(
          plan: settings,
          unitCost: quote,
          confirm: ops.confirm,
          alive: () => context.mounted && alive(),
        );
      },
    );
  }
}
