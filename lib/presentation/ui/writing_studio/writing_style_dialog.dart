import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_studio_dialog.dart';

Future<({String prefix, String global})?> showWritingStyleDialog(
  BuildContext context, {
  required String initialPrefix,
  required String initialGlobal,
}) => showStudioDialog<({String prefix, String global})>(
  context: context,
  builder: (_) => _WritingStyleDialog(
    initialPrefix: initialPrefix,
    initialGlobal: initialGlobal,
  ),
);

class _WritingStyleDialog extends StatefulWidget {
  const _WritingStyleDialog({
    required this.initialPrefix,
    required this.initialGlobal,
  });

  final String initialPrefix;
  final String initialGlobal;

  @override
  State<_WritingStyleDialog> createState() => _WritingStyleDialogState();
}

class _WritingStyleDialogState extends State<_WritingStyleDialog> {
  late final _prefix = TextEditingController(text: widget.initialPrefix);
  late final _global = TextEditingController(text: widget.initialGlobal);

  @override
  void dispose() {
    _prefix.dispose();
    _global.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return StudioDialogFrame(
      width: 520,
      title: l.wsStyleTitle,
      subtitle: l.wsStyleScope,
      closeTooltip: l.common_close,
      actions: [
        StudioDialogBtn(
          label: l.common_cancel,
          onPressed: () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          key: const Key('writing-style-save'),
          label: l.common_save,
          tone: StudioDialogBtnTone.primary,
          onPressed: () => Navigator.pop(context, (
            prefix: _prefix.text,
            global: _global.text,
          )),
        ),
      ],
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            StudioField(
              label: l.wsBeforePrompt,
              child: StudioTextField(
                key: const Key('writing-style-prefix'),
                controller: _prefix,
                minLines: 3,
                maxLines: 5,
                hint: l.wsBeforeHint,
              ),
            ),
            StudioField(
              label: l.wsGlobalStyle,
              trailing: l.wsAfterPrompt,
              child: StudioTextField(
                key: const Key('writing-style-global'),
                controller: _global,
                minLines: 3,
                maxLines: 5,
                hint: l.wsGlobalStyleHint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
