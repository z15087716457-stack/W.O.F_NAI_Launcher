import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'codex_contract.dart';
import 'online_contract.dart';
import 'online_format.dart';
import 'online_parts.dart';

String codexVolumeLabel(BuildContext context, CodexUiVolume? v) {
  final l10n = context.l10n;
  return switch (v) {
    null => l10n.codex_volAll,
    CodexUiVolume.codex => l10n.codex_volCodex,
    CodexUiVolume.string => l10n.codex_volString,
    CodexUiVolume.composition => l10n.codex_volComposition,
    CodexUiVolume.pack => l10n.codex_volPack,
  };
}

/// 15 本法典四卷书目选择弹窗。
Future<void> showCodexBookModal(
  BuildContext context, {
  required CodexViewData data,
  required CodexActions actions,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .42),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: _CodexBookModalBody(data: data, actions: actions),
    ),
  );
}

class _CodexBookModalBody extends StatefulWidget {
  const _CodexBookModalBody({required this.data, required this.actions});
  final CodexViewData data;
  final CodexActions actions;

  @override
  State<_CodexBookModalBody> createState() => _CodexBookModalBodyState();
}

class _CodexBookModalBodyState extends State<_CodexBookModalBody> {
  CodexUiVolume? _volume;
  String _filter = '';
  late bool _allowNsfw = widget.data.allowNsfw;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final books = widget.data.codexes.where((b) {
      if (_volume != null && b.volume != _volume) return false;
      final q = _filter.trim().toLowerCase();
      if (q.isNotEmpty) {
        final hay = '${b.title} ${b.author} ${b.exampleModel} ${b.source} ${b.id}'
            .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return UiPopoverSurface(
      key: const Key('codex-book-modal'),
      width: 768,
      radius: 14,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OnlinePopHeader(
              children: [
                UiGlyph(UiGlyphs.book, size: 15, color: c.evo),
                Text(l10n.codex_bookModalTitle),
                UiMini('${widget.data.codexes.length}'),
                const Spacer(),
                UiIconBox(
                  glyph: UiGlyphs.close,
                  size: 26,
                  glyphSize: 14,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 6,
                        children: [
                          for (final vol in <CodexUiVolume?>[
                            null,
                            CodexUiVolume.codex,
                            CodexUiVolume.string,
                            CodexUiVolume.composition,
                            CodexUiVolume.pack,
                          ])
                            UiFilterChip(
                              key: Key('codex-vol-${vol?.name ?? 'all'}'),
                              label: codexVolumeLabel(context, vol),
                              selected: _volume == vol,
                              count: vol == null
                                  ? widget.data.codexes.length
                                  : widget.data.codexes
                                        .where((b) => b.volume == vol)
                                        .length,
                              onTap: () => setState(() => _volume = vol),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    height: 30,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: c.line),
                      ),
                      child: Row(
                        spacing: 6,
                        children: [
                          UiGlyph(UiGlyphs.search, size: 13, color: c.faint),
                          Expanded(
                            child: TextField(
                              style: UiText.sans(12.5, color: c.ink),
                              cursorColor: c.accent,
                              cursorHeight: 14,
                              decoration: uiBareDecoration(
                                hintText: l10n.codex_bookSearchHint,
                                hintStyle: UiText.sans(12, color: c.faint),
                              ),
                              onChanged: (v) => setState(() => _filter = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                shrinkWrap: true,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  mainAxisExtent: 94,
                ),
                itemCount: books.length,
                itemBuilder: (context, index) {
                  final b = books[index];
                  final locked = b.nsfw && !_allowNsfw;
                  final active = b.id == widget.data.activeBookId;
                  return Opacity(
                    opacity: locked ? .76 : 1,
                    child: UiPressable(
                      key: Key('codex-book-item-${b.id}'),
                      onTap: () {
                        if (locked) {
                          setState(() => _allowNsfw = true);
                          widget.actions.onAllowNsfwChanged(true);
                        }
                        Navigator.of(context).pop();
                        widget.actions.onSelectBook(b.id);
                      },
                      builder: (context, hover) => Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: active
                              ? Color.alphaBlend(
                                  c.evo.withValues(alpha: .09),
                                  c.panel,
                                )
                              : (hover ? c.hover : c.panel),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active
                                ? c.evo
                                : (hover ? c.strong : c.line),
                            width: active ? 1.5 : 1,
                          ),
                          boxShadow: active
                              ? [
                                  BoxShadow(
                                    color: c.evo.withValues(alpha: .16),
                                    spreadRadius: 1,
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          spacing: 10,
                          children: [
                            Container(
                              width: 56,
                              height: 76,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: c.control,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: active
                                      ? c.evo.withValues(alpha: .5)
                                      : c.line,
                                ),
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (b.cover != null)
                                    Image(
                                      image: b.cover!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Center(
                                        child: UiGlyph(
                                          UiGlyphs.book,
                                          size: 18,
                                          color: c.faint,
                                        ),
                                      ),
                                    )
                                  else
                                    Center(
                                      child: UiGlyph(
                                        UiGlyphs.book,
                                        size: 18,
                                        color: c.faint,
                                      ),
                                    ),
                                  if (locked)
                                    Container(
                                      color: Colors.black.withValues(alpha: .42),
                                      alignment: Alignment.center,
                                      child: const UiGlyph(
                                        UiGlyphs.lock,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    spacing: 5,
                                    children: [
                                      Container(
                                        height: 18,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                        ),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: c.evoBg,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          codexVolumeLabel(context, b.volume),
                                          style: UiText.sans(
                                            10.5,
                                            weight: FontWeight.w600,
                                            color: c.evo,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          b.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            13,
                                            weight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                      ),
                                      if (locked)
                                        Tooltip(
                                          message: l10n.codex_bookLockedNsfw,
                                          child: const UiMini(
                                            'R18',
                                            tone: UiMiniTone.error,
                                          ),
                                        )
                                      else if (b.nsfw)
                                        const UiMini(
                                          'NSFW',
                                          tone: UiMiniTone.warn,
                                        ),
                                      if (b.loaded)
                                        UiMini(
                                          l10n.codex_bookLoaded,
                                          tone: UiMiniTone.ok,
                                        ),
                                    ],
                                  ),
                                  if (b.author.isNotEmpty)
                                    Text(
                                      b.author,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.sans(11, color: c.muted),
                                    ),
                                  Row(
                                    spacing: 5,
                                    children: [
                                      Text(
                                        l10n.codex_bookEntries(b.entryCount),
                                        style: UiText.mono(10.5, color: c.faint),
                                      ),
                                      if (b.version.isNotEmpty) ...[
                                        Text(
                                          '·',
                                          style: UiText.sans(
                                            10.5,
                                            color: c.faint,
                                          ),
                                        ),
                                        Text(
                                          b.version,
                                          style: UiText.mono(
                                            10.5,
                                            color: c.faint,
                                          ),
                                        ),
                                      ],
                                      if (b.hasFullOriginal)
                                        UiMini(
                                          l10n.codex_bookHasOriginal,
                                          tone: UiMiniTone.ok,
                                        )
                                      else if (b.hasPartialOriginal)
                                        UiMini(l10n.codex_bookPartialOriginal)
                                      else
                                        UiMini(l10n.codex_bookNoOriginal),
                                      if (b.exampleModel.isNotEmpty)
                                        Flexible(
                                          child: UiMini(b.exampleModel),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 法典图鉴 4 模式「发送到生图」浮层：默认追加，支持替换含角色框 / 只替换词 / 复用原图参数。
class CodexSendPopover extends StatefulWidget {
  const CodexSendPopover({
    super.key,
    required this.entryKey,
    required this.sendContext,
    required this.hasParsedParams,
    required this.characterCount,
    required this.onClose,
    required this.onSend,
  });

  final String entryKey;
  final OnlineSendContext sendContext;
  final bool hasParsedParams;
  final int characterCount;
  final VoidCallback onClose;
  final void Function(OnlineSendMode mode, {bool remember}) onSend;

  @override
  State<CodexSendPopover> createState() => _CodexSendPopoverState();
}

class _CodexSendPopoverState extends State<CodexSendPopover> {
  OnlineSendMode? _mode;
  var _remember = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final send = widget.sendContext;
    final preferred = _mode ?? send.remembered ?? OnlineSendMode.append;
    final mode =
        preferred == OnlineSendMode.withParams && !widget.hasParsedParams
        ? OnlineSendMode.append
        : preferred;

    Widget option(OnlineSendMode m, String title, String desc) {
      final enabled = m != OnlineSendMode.withParams || widget.hasParsedParams;
      final on = mode == m && enabled;
      return Opacity(
        opacity: enabled ? 1 : .5,
        child: UiPressable(
          key: Key('codex-send-${m.name}'),
          onTap: enabled ? () => setState(() => _mode = m) : null,
          builder: (context, hover) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: on
                  ? Color.alphaBlend(c.accent.withValues(alpha: .04), c.raised)
                  : (hover ? c.hover : null),
              border: Border.all(color: on ? c.accent : c.line),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: UiRadio(value: on),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        enabled ? desc : l10n.codex_sendParamsNeedParse,
                        style: UiText.sans(11.5, color: c.muted, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    void go() {
      widget.onClose();
      widget.onSend(mode, remember: _remember);
    }

    return UiPopoverSurface(
      key: const Key('codex-send-popover'),
      width: 392,
      child: Focus(
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.enter) {
            go();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OnlinePopHeader(
              children: [
                Text(l10n.online_send),
                const Spacer(),
                UiPressable(
                  onTap: () => setState(() => _remember = !_remember),
                  builder: (context, _) => Row(
                    spacing: 8,
                    children: [
                      Text(
                        l10n.online_sendRemember,
                        style: UiText.sans(12, color: c.muted),
                      ),
                      UiCheckBox(value: _remember),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  option(
                    OnlineSendMode.append,
                    l10n.codex_sendAppend,
                    l10n.codex_sendAppendDesc,
                  ),
                  option(
                    OnlineSendMode.replace,
                    widget.characterCount > 0
                        ? l10n.codex_sendReplaceWithChars(widget.characterCount)
                        : l10n.online_sendReplace,
                    send.characterCount > 0
                        ? l10n.online_sendReplaceDesc(send.characterCount)
                        : l10n.online_sendReplaceDescNone,
                  ),
                  option(
                    OnlineSendMode.promptOnly,
                    l10n.online_sendPromptOnly,
                    l10n.online_sendPromptOnlyDesc,
                  ),
                  option(
                    OnlineSendMode.withParams,
                    l10n.online_sendParams,
                    l10n.online_sendParamsDesc,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 2, right: 2),
                    child: OnlineNote(
                      send.promptLength > 0
                          ? l10n.online_sendNote(send.promptLength)
                          : l10n.online_sendNoteEmpty,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
              decoration: BoxDecoration(
                color: c.panel,
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: Row(
                spacing: 8,
                children: [
                  const Spacer(),
                  UiBtn(
                    onTap: widget.onClose,
                    children: [Text(l10n.online_cancel)],
                  ),
                  UiBtn(
                    key: const Key('codex-send-go'),
                    tone: UiBtnTone.primary,
                    onTap: go,
                    children: [
                      const UiGlyph(UiGlyphs.send, size: 14),
                      Text(l10n.online_sendGo),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 高级搜索语法快捷插入浮层。
class CodexSyntaxPopover extends StatelessWidget {
  const CodexSyntaxPopover({
    super.key,
    required this.onInsert,
    required this.onClose,
  });

  final ValueChanged<String> onInsert;
  final VoidCallback onClose;

  static const _tokens = [
    'title:',
    'prompt:',
    'negative:',
    'note:',
    'path:',
    'has:original',
    'fav:true',
    '-monochrome',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    return UiPopoverSurface(
      key: const Key('codex-syntax-popover'),
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OnlinePopHeader(
            children: [
              UiGlyph(UiGlyphs.code, size: 14, color: c.accent),
              Text(l10n.codex_syntaxTitle),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(
                  l10n.codex_syntaxDesc,
                  style: UiText.sans(12, color: c.muted, height: 1.5),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final token in _tokens)
                      UiPressable(
                        onTap: () {
                          onInsert(token);
                          onClose();
                        },
                        builder: (context, hover) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: hover ? c.hover : c.control,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: c.line),
                          ),
                          child: Text(
                            token,
                            style: UiText.mono(
                              12,
                              weight: FontWeight.w600,
                              color: c.accent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 关于法典图鉴（含朋友原站归属、实时 Release 与外链）。
Future<void> showCodexAboutDialog(
  BuildContext context, {
  required CodexViewData data,
  required CodexActions actions,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .42),
    builder: (ctx) {
      final c = ctx.ui;
      final l10n = ctx.l10n;
      final about = data.about;
      return Dialog(
        backgroundColor: Colors.transparent,
        child: UiPopoverSurface(
          width: 480,
          radius: 14,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 540),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OnlinePopHeader(
                  children: [
                    const OnlineSourceMark(OnlineSource.codexAtlas, size: 22),
                    Text(l10n.codex_aboutSite),
                    if (data.releaseShort.isNotEmpty)
                      UiMini(data.releaseShort, tone: UiMiniTone.accent),
                    const Spacer(),
                    UiIconBox(
                      glyph: UiGlyphs.close,
                      size: 26,
                      glyphSize: 14,
                      onTap: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Text(
                          about.intro.isNotEmpty
                              ? about.intro
                              : l10n.codex_aboutCredit,
                          style: UiText.sans(12.5, color: c.ink, height: 1.6),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            UiMini(
                              data.fromDiskCache
                                  ? l10n.codex_releaseCached
                                  : data.viaProxy
                                  ? l10n.codex_releaseProxy
                                  : l10n.codex_releaseDirect,
                              tone: UiMiniTone.ok,
                            ),
                            UiMini(
                              l10n.codex_bookEntries(
                                data.codexes.fold<int>(
                                  0,
                                  (sum, b) => sum + b.entryCount,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (about.links.isNotEmpty) ...[
                          Text(
                            l10n.codex_aboutLinks,
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w700,
                              color: c.muted,
                            ),
                          ),
                          for (final link in about.links)
                            UiPressable(
                              onTap: () => actions.onOpenUrl(link.url),
                              builder: (context, hover) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: hover ? c.hover : c.control,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  spacing: 8,
                                  children: [
                                    UiGlyph(
                                      UiGlyphs.external,
                                      size: 13,
                                      color: c.accent,
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            link.label,
                                            style: UiText.sans(
                                              12.5,
                                              weight: FontWeight.w600,
                                              color: c.ink,
                                            ),
                                          ),
                                          if (link.desc.isNotEmpty)
                                            Text(
                                              link.desc,
                                              style: UiText.sans(
                                                11.5,
                                                color: c.muted,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                        if (about.tips.isNotEmpty) ...[
                          Text(
                            l10n.codex_aboutTips,
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w700,
                              color: c.muted,
                            ),
                          ),
                          for (final tip in about.tips)
                            Text(
                              '• $tip',
                              style: UiText.sans(
                                12,
                                color: c.muted,
                                height: 1.5,
                              ),
                            ),
                        ],
                        if (about.credits.isNotEmpty) ...[
                          Text(
                            l10n.codex_aboutCredits,
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w700,
                              color: c.muted,
                            ),
                          ),
                          for (final cr in about.credits)
                            Text(
                              '• $cr',
                              style: UiText.sans(
                                12,
                                color: c.muted,
                                height: 1.5,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: c.panel,
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      UiBtn(
                        onTap: () => actions.onOpenUrl(
                          'https://novelai.quicktagcloud.com/?c=${data.activeBookId}',
                        ),
                        children: [
                          const UiGlyph(UiGlyphs.external, size: 13),
                          Text(l10n.codex_openOriginalSite),
                        ],
                      ),
                      const Spacer(),
                      UiBtn(
                        tone: UiBtnTone.primary,
                        onTap: () => Navigator.of(ctx).pop(),
                        children: [Text(l10n.common_close)],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

String codexFormatCount(int n) => OnlineFormat.count(n);
