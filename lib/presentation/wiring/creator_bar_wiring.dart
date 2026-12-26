import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/anlas_calculator.dart';
import '../providers/generation/image_workflow_controller.dart';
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
      oneTimeCost: ref.watch(
        generationRequestParamsProvider.select(
          AnlasCalculator.resolveVibeEncodingCost,
        ),
      ),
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
