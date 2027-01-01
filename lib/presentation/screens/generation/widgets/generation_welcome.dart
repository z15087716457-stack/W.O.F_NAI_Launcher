import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../../providers/canvas_channel_provider.dart';
import '../../../providers/tips_provider.dart';
import '../../../ui/channel/channel_contract.dart';
import '../../../ui/channel/channel_geometry.dart';
import '../../../ui/channel/channel_layer.dart';
import '../../../widgets/branding/brand_entry_scene.dart';
import '../../../widgets/common/tip_welcome.dart';

/// Calm canvas empty state. A tip is chosen once per visit, never on a timer.
class GenerationWelcome extends StatelessWidget {
  const GenerationWelcome({super.key});

  @override
  Widget build(BuildContext context) {
    if (!ChannelHostBackdropScope.activeOf(context)) {
      return _buildWelcome(TipBackdrop.none);
    }
    return const _BackdropAwareGenerationWelcome();
  }
}

class _BackdropAwareGenerationWelcome extends ConsumerWidget {
  const _BackdropAwareGenerationWelcome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backdrop = ref.watch(
      canvasChannelNotifierProvider.select((s) {
        if (s.mode == ChannelMode.off) return TipBackdrop.none;
        if (s.level == ChannelLevel.soft) return TipBackdrop.themed;
        return switch (ChannelEnv.of(s).activeTheme) {
          ChannelTheme.level0 ||
          ChannelTheme.searail ||
          ChannelTheme.lanterndrift ||
          ChannelTheme.nuclearWinter ||
          ChannelTheme.brutalistDam ||
          ChannelTheme.hangingCity ||
          ChannelTheme.oneillColony ||
          ChannelTheme.whiteFoundry ||
          ChannelTheme.tideBells ||
          ChannelTheme.sleepingHarbor ||
          ChannelTheme.eighthAfternoon ||
          ChannelTheme.afterTheEbb ||
          ChannelTheme.ringSea ||
          ChannelTheme.northCoast ||
          ChannelTheme.deepBlue ||
          ChannelTheme.glassAge ||
          ChannelTheme.seaWall ||
          ChannelTheme.warmBed ||
          ChannelTheme.leviathanWall ||
          ChannelTheme.districtZero => TipBackdrop.mixed,
          _ => TipBackdrop.themed,
        };
      }),
    );
    return _buildWelcome(backdrop);
  }
}

Widget _buildWelcome(TipBackdrop backdrop) => TipWelcome(
  surface: TipSurface.studio,
  logoAspectRatio: 1111 / 547,
  logoWidthFor: (column) => math.min(300, column * .8),
  logoBuilder: (width) => BrandLogo(width: width),
  backdrop: backdrop,
);
