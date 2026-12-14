part of 'writing_studio_view.dart';

class _WritingPasteIntent extends Intent {
  const _WritingPasteIntent();
}

extension _WriterAttachments on _WritingStudioViewState {
  static Color _attachmentBlue(UiColors c) =>
      c.dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);

  static String _attachmentBadge(WritingAttachment file) {
    final dot = file.name.lastIndexOf('.');
    if (dot >= 0 && dot < file.name.length - 1) {
      final ext = file.name.substring(dot + 1).trim().toUpperCase();
      if (ext == 'MARKDOWN') return 'MD';
      if (ext == 'JPEG') return 'JPG';
      if (ext.isNotEmpty && ext.length <= 5) return ext;
    }
    if (file.bytes != null) {
      return switch (file.mimeType?.toLowerCase()) {
        'image/png' => 'PNG',
        'image/jpeg' => 'JPG',
        'image/webp' => 'WEBP',
        'image/gif' => 'GIF',
        _ => 'IMG',
      };
    }
    return 'FILE';
  }

  bool _canSendFiles(List<WritingAttachment> files) {
    final d = widget.data;
    if (!files.any((file) => file.bytes != null) ||
        d.availableModels.any(
          (m) =>
              m.vision &&
              m.matches(d.resolvedWriterProviderId, d.resolvedWriterModelId),
        )) {
      return true;
    }
    _message(context.l10n.wsImageModel);
    return false;
  }

  void _insertComposerText(String text) {
    if (text.isEmpty) return;
    final value = _composerCtrl.value;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : value.text.length;
    final end = sel.isValid ? sel.end : value.text.length;
    final next = value.text.replaceRange(start, end, text);
    final caret = start + text.length;
    _composerCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: caret),
    );
    _mutate(_saveInput);
  }

  void _appendAttachments(List<WritingAttachment> files) {
    if (files.isEmpty) return;
    final draft = _draft(widget.data);
    _mutate(() => draft.attachments.addAll(files));
    if (draft == _draft(widget.data)) _composerFocus.requestFocus();
  }

  Future<void> _pasteAttachments() async {
    final handler = widget.actions.onPasteAttachments;
    if (handler == null) {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      if (mounted && clip?.text != null) {
        _insertComposerText(clip!.text!);
      }
      return;
    }
    final draft = _draft(widget.data);
    _mutate(() => _readingAttachments = true);
    try {
      final result = await handler();
      if (!mounted) return;
      _mutate(() {
        _readingAttachments = false;
        if (result.attachments.isNotEmpty) {
          draft.attachments.addAll(result.attachments);
        }
      });
      if (result.text != null && result.text!.isNotEmpty) {
        _insertComposerText(result.text!);
      }
      if (draft == _draft(widget.data)) _composerFocus.requestFocus();
    } catch (_) {
      if (mounted) _mutate(() => _readingAttachments = false);
    }
  }

  Future<void> _pickFiles() async {
    final draft = _draft(widget.data);
    _mutate(() => _readingAttachments = true);
    final files = await widget.actions.onPickAttachments!();
    if (!mounted) return;
    _mutate(() {
      _readingAttachments = false;
      draft.attachments.addAll(files);
    });
    if (draft == _draft(widget.data)) _composerFocus.requestFocus();
  }

  void _previewFile(WritingAttachment file) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _Sheet(
        file.name,
        width: 680,
        height: 560,
        child: file.bytes != null
            ? InteractiveViewer(
                child: Image.memory(file.bytes!, fit: BoxFit.contain),
              )
            : SingleChildScrollView(
                child: SizedBox(
                  width: double.infinity,
                  child: SelectableText(
                    file.text!,
                    style: UiText.sans(14, height: 1.68, color: ctx.ui.ink),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _fileChip(WritingAttachment file, {VoidCallback? remove, int? index}) {
    final c = context.ui;
    final blue = _attachmentBlue(c);
    final badge = _attachmentBadge(file);
    return Material(
      color: c.dark
          ? Color.lerp(c.control, blue, 0.05)!
          : Color.lerp(c.control, blue, 0.035)!,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: blue.withValues(alpha: c.dark ? 0.28 : 0.24)),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tooltip(
              message: file.name,
              child: InkWell(
                key: index == null ? null : Key('writing-file-$index'),
                borderRadius: BorderRadius.circular(9),
                onTap: () => _previewFile(file),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 236),
                  padding: EdgeInsets.fromLTRB(
                    6,
                    5,
                    remove == null ? 8 : 4,
                    5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (file.bytes case final bytes?)
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: blue.withValues(
                              alpha: c.dark ? 0.16 : 0.11,
                            ),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: blue.withValues(alpha: 0.30),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.memory(
                            bytes,
                            width: 26,
                            height: 26,
                            cacheWidth: 72,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Center(
                              child: Icon(
                                Icons.image_outlined,
                                size: 15,
                                color: blue,
                              ),
                            ),
                          ),
                        )
                      else
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: blue.withValues(
                              alpha: c.dark ? 0.16 : 0.11,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          alignment: Alignment.center,
                          child: UiGlyph(UiGlyphs.file, size: 14, color: blue),
                        ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            12.5,
                            weight: FontWeight.w500,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        key: index == null
                            ? null
                            : Key('writing-file-badge-$index'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: blue.withValues(alpha: c.dark ? 0.17 : 0.11),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badge,
                          style: UiText.mono(
                            9.5,
                            weight: FontWeight.w600,
                            color: blue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (remove != null)
            Tooltip(
              message: context.l10n.ag_attachmentRemove,
              child: InkWell(
                key: Key('writing-remove-file-$index'),
                borderRadius: BorderRadius.circular(6),
                onTap: remove,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 7, 6),
                  child: UiGlyph(UiGlyphs.close, size: 13.5, color: c.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
