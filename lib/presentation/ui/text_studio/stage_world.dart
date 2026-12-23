import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../channel/channel_contract.dart';
import '../channel/channel_format.dart';
import '../channel/channel_layer.dart';
import '../channel/channel_shader_worlds.dart';
import '../kit/ui_studio_dialog.dart';

/// Only bundled worlds can be selected. A project never supplies executable
/// scene code or paths. Old readers still get the ordinary backdrop image.
abstract final class StageWorld {
  static ChannelTheme? theme(String id) => ChannelSettings.shaderWorlds
      .where((t) => id == t.name || t.hasAltView && id == '${t.name}/alt')
      .firstOrNull;

  static String label(BuildContext context, String id) {
    final t = theme(id);
    if (t == null) return context.l10n.stageReadBackdrop;
    final alt = ChannelFormat.altViewLabel(
      context,
      t,
      altView: id.endsWith('/alt'),
    );
    return [ChannelFormat.name(context, t), if (alt != null) alt].join(' · ');
  }

  static Widget picker(
    BuildContext context,
    String value,
    ValueChanged<String> change,
  ) {
    return StudioSelect<String>(
      key: const Key('rp-stage-world'),
      value: theme(value) == null ? '' : value,
      compact: true,
      options: [
        for (final id in [
          '',
          for (final t in ChannelSettings.shaderWorlds) ...[
            t.name,
            if (t.hasAltView) '${t.name}/alt',
          ],
        ])
          StudioSelectOption(value: id, label: label(context, id)),
      ],
      onChanged: change,
    );
  }

  static Widget background(
    String id, {
    required Widget fallback,
    required bool motion,
  }) {
    final t = theme(id);
    if (t == null) return fallback;
    return _Scene(
      key: ValueKey(id),
      theme: t,
      alternate: id.endsWith('/alt'),
      motion: motion,
      fallback: fallback,
    );
  }
}

class _Scene extends StatelessWidget {
  const _Scene({
    super.key,
    required this.theme,
    required this.alternate,
    required this.motion,
    required this.fallback,
  });
  final ChannelTheme theme;
  final bool alternate, motion;
  final Widget fallback;
  @override
  Widget build(BuildContext context) {
    final engine = ChannelShaderEngine.instance;
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: engine,
        child: ChannelBackdrop(
          pass: ChannelPaintPass.scene,
          data: ChannelViewData(
            settings: ChannelSettings(
              mode: ChannelMode.fixed,
              fixed: theme,
              altView: alternate,
              motion: motion,
              ruler: false,
            ),
            camera: const ChannelCamera(offset: Offset.zero, scale: 1),
            now: DateTime(2000),
            welcome: true,
            mouseParallax: false,
            interactiveRect: Rect.zero,
          ),
        ),
        builder: (_, world) => Stack(
          fit: StackFit.expand,
          children: [
            if (!engine.isReady(theme)) fallback,
            Opacity(opacity: engine.isReady(theme) ? 1 : 0, child: world),
          ],
        ),
      ),
    );
  }
}
