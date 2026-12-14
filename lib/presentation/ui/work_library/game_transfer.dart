import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_package.dart';
import '../../../data/models/work_library.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_progress.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'jacket.dart';

typedef GameDelivery = ({LibraryWork work, bool play});

/// A static receipt. No game surface, sound player or model is constructed here.
Future<GameDelivery?> showGamePackage(
  BuildContext context, {
  required Future<GamePackage> Function() package,
  required Future<LibraryWork?> Function(GamePackage) confirm,
  GameImport Function(GamePackage)? inspect,
  bool publish = false,
}) => showStudioDialog<GameDelivery>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _Transfer(
    package: package,
    inspect: inspect,
    confirm: confirm,
    publish: publish,
  ),
);

class _Transfer extends StatefulWidget {
  const _Transfer({
    required this.package,
    required this.inspect,
    required this.confirm,
    required this.publish,
  });
  final Future<GamePackage> Function() package;
  final GameImport Function(GamePackage)? inspect;
  final Future<LibraryWork?> Function(GamePackage) confirm;
  final bool publish;
  @override
  State<_Transfer> createState() => _TransferState();
}

class _TransferState extends State<_Transfer> {
  late final package = Future.sync(widget.package);
  bool busy = false;
  PackageIssue? problem;

  Future<void> _accept(GamePackage package, bool play) async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final work = await widget.confirm(package);
      if (!mounted) return;
      if (work != null) {
        Navigator.pop(context, (work: work, play: play));
        return;
      }
    } on PackageIssue catch (issue) {
      problem = issue;
    }
    if (mounted) setState(() => busy = false);
  }

  String _error(Object? issue) {
    final l = context.l10n;
    return switch (issue) {
      PackageIssue.version => l.gwShareNeeds,
      PackageIssue.platform => l.gwShareNeedsPC,
      PackageIssue.incomplete => l.gwShareCheck,
      PackageIssue.changed => l.gwConflict,
      PackageIssue.write => l.gwShareWriteError,
      PackageIssue.read => l.gwShareReadError,
      _ => l.gwShareInvalid,
    };
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: package,
    builder: (context, snapshot) {
      final l = context.l10n, c = context.ui;
      final bundle = snapshot.data;
      final status = bundle == null ? null : widget.inspect?.call(bundle);
      final canInstall = switch (status) {
        GameImport.author || GameImport.conflict || GameImport.older => false,
        _ => true,
      };
      final close = busy ? null : () => Navigator.maybePop(context);
      return PopScope(
        canPop: !busy,
        child: StudioDialogFrame(
          title: widget.inspect == null ? l.gwShareTitle : l.gwShareReceive,
          width: 500,
          showCloseButton: !busy,
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bundle != null)
                  _preview(bundle, status)
                else if (!snapshot.hasError) ...[
                  const UiProgressBar(),
                  const SizedBox(height: 14),
                  Text(
                    l.gwSharePreparing,
                    style: UiText.sans(13, color: c.muted),
                  ),
                ],
                if (snapshot.hasError || problem != null)
                  Text(
                    _error(snapshot.error ?? problem),
                    style: UiText.sans(13, color: c.error),
                  ),
              ],
            ),
          ),
          actions: [
            StudioDialogBtn(label: l.common_cancel, onPressed: close),
            if (bundle != null && canInstall) ...[
              if (status == GameImport.fresh && !bundle.game.requiresHost)
                StudioDialogBtn(
                  label: l.gwShareNew,
                  onPressed: busy ? null : () => _accept(bundle, false),
                ),
              StudioDialogBtn(
                key: const ValueKey('game-transfer-confirm'),
                label: switch (status) {
                  null => l.gwShareWrite,
                  GameImport.installed => l.gwShareReplay,
                  GameImport.upgrade => l.gwSharePatch,
                  _ =>
                    bundle.game.requiresHost ? l.gwShareNew : l.gwShareLaunch,
                },
                tone: StudioDialogBtnTone.primary,
                loading: busy,
                onPressed: busy
                    ? null
                    : () => _accept(
                        bundle,
                        status == GameImport.fresh && !bundle.game.requiresHost,
                      ),
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _preview(GamePackage bundle, GameImport? status) {
    final l = context.l10n, c = context.ui;
    final game = bundle.game, cover = bundle.cover;
    final summary = switch (status) {
      GameImport.author => l.gwShareOwner,
      GameImport.conflict => l.gwShareConflict,
      GameImport.older => l.gwShareOlder,
      GameImport.installed => l.gwShareReady,
      GameImport.upgrade => l.gwShareUpgrade,
      GameImport.fresh => game.requiresHost ? l.gwShareNoModel : null,
      null => widget.publish ? l.gwSharePublish : null,
    };
    final size = bundle.bytes.length;
    final parts = [
      if (game.credit.isNotEmpty) game.credit,
      if (game.scenes.isNotEmpty) '${game.scenes.length} ${l.gwPageCount}',
      if (size >= 1048576)
        '${(size / 1048576).toStringAsFixed(1)} MiB'
      else
        '${(size / 1024).ceil()} KiB',
    ];
    final contents = [
      if (bundle.images.isNotEmpty)
        '${bundle.images.length} ${l.gwSharePicture}',
      if (bundle.audio.isNotEmpty) '${bundle.audio.length} ${l.gwShareSound}',
    ];
    Widget detail(
      String title,
      String text,
      String glyph,
      Color color,
    ) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        spacing: 18,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  title,
                  style: UiText.sans(13, weight: FontWeight.w600, color: c.ink),
                ),
                Text(text, style: UiText.sans(12, color: c.muted, height: 1.5)),
              ],
            ),
          ),
          UiGlyph(glyph, color: color, size: 16),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: AspectRatio(
            aspectRatio: 2.86,
            child: cover == null
                ? printImage(0, width: 986)
                : Image.memory(
                    cover,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => printImage(0),
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 5,
                children: [
                  Text(game.title, style: literaryType(20, c.ink)),
                  Text(
                    parts.join('  ·  '),
                    style: UiText.sans(12, color: c.muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'v${bundle.edition}',
                style: UiText.mono(12, color: c.muted),
              ),
            ),
          ],
        ),
        if (status != null && game.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              game.description,
              style: UiText.sans(13, color: c.ink, height: 1.6),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 6),
          child: SizedBox(height: 1, child: ColoredBox(color: c.border)),
        ),
        detail(
          contents.isEmpty ? l.gwShareParts : contents.join('  ·  '),
          game.requiresHost
              ? l.gwShareRequired
              : game.direction != null || game.hasWorld
              ? l.gwShareOptional
              : l.gwShareLocal,
          game.requiresHost ? UiGlyphs.info : UiGlyphs.check,
          game.requiresHost ? c.goldInk : c.ok,
        ),
        if (status == null)
          detail(l.gwSharePrivate, l.gwShareOmit, UiGlyphs.lock, c.muted),
        if (summary != null)
          Padding(
            padding: const EdgeInsets.only(top: 5, bottom: 4),
            child: Text(
              summary,
              style: UiText.sans(
                12,
                color: switch (status) {
                  GameImport.author ||
                  GameImport.conflict ||
                  GameImport.older => c.goldInk,
                  _ => c.muted,
                },
              ),
            ),
          ),
      ],
    );
  }
}
