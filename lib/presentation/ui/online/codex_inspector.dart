import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'codex_contract.dart';
import 'online_contract.dart';
import 'online_parts.dart';

/// 法典图鉴检查器（348px，亦复用于全屏大图查看器右侧）。
/// 严格对齐原型：紧凑顶栏 + 预览图浮层胶囊 + 标题/元信息/可点面包屑 +
/// 紧凑标本芯片条 + 原图参数 2 列格 + 连续内联分词 Prompt 流 +
/// 3 行折叠负面 + 角色框 + 备注 + 竖排画风串反查 + 3×2 相近画风网格 +
/// 无缝分体主按钮与三等宽操作按钮。
class CodexInspector extends StatefulWidget {
  const CodexInspector({
    super.key,
    required this.codex,
    required this.sendContext,
    required this.actions,
    required this.onOpenViewer,
    required this.onRequestSend,
    required this.onChooseSend,
    this.onCollapse,
    this.viewer = false,
  });

  final CodexViewData codex;
  final OnlineSendContext sendContext;
  final CodexActions actions;
  final VoidCallback onOpenViewer;
  final void Function(String entryKey, UiPopoverAnchor anchor) onRequestSend;
  final void Function(String entryKey, UiPopoverAnchor anchor) onChooseSend;
  final VoidCallback? onCollapse;
  final bool viewer;

  @override
  State<CodexInspector> createState() => _CodexInspectorState();
}

class _CodexInspectorState extends State<CodexInspector> {
  bool _negExpanded = false;
  bool _noteExpanded = false;
  bool _stringsExpanded = false;
  bool _nearExpanded = false;

  @override
  void didUpdateWidget(covariant CodexInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDetail = oldWidget.codex.detail;
    final newDetail = widget.codex.detail;
    if (oldDetail?.card.key != newDetail?.card.key) {
      _negExpanded = false;
      _noteExpanded = false;
      final sameArtistSpecimen =
          oldDetail != null &&
          newDetail != null &&
          newDetail.specimens.any((s) => s.entryKey == oldDetail.card.key);
      if (!sameArtistSpecimen) {
        _stringsExpanded = false;
        _nearExpanded = false;
      }
    }
  }

  static String _formatCount(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  static String _formatWeight(double w) {
    if (w == w.roundToDouble()) return w.toInt().toString();
    final s = w.toStringAsFixed(2);
    return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
  }

  static String _cleanSpecimenLabel(String raw) =>
      raw.replaceAll(RegExp(r'\(.*?\)|（.*?）'), '').trim();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final detail = widget.codex.detail;

    return Container(
      key: Key(widget.viewer ? 'codex-viewer-inspector' : 'codex-inspector'),
      width: widget.viewer ? 368 : 348,
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(left: BorderSide(color: c.line)),
      ),
      child: detail == null
          ? _buildEmpty(context)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context, detail),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        if (!widget.viewer) _buildPreview(context, detail),
                        _buildTitleAndMeta(context, detail),
                        if (detail.styleParentName != null ||
                            detail.styleGroupName != null)
                          _buildStyleSummary(context, detail),
                        if (detail.card.isSingleArtist ||
                            detail.postCount != null ||
                            detail.medianWeight != null ||
                            detail.artistRank != null)
                          _buildArtistStatsAndRank(context, detail),
                        if (detail.specimens.length > 1)
                          _buildSpecimens(context, detail),
                        if (detail.parsedParams != null)
                          _buildParsedParams(context, detail.parsedParams!),
                        if (detail.parseError != null)
                          OnlineNote(detail.parseError!, glyph: UiGlyphs.alert),
                        _buildPromptSection(context, detail),
                        if (detail.negative.isNotEmpty)
                          _buildNegativeSection(context, detail),
                        if (detail.characters.isNotEmpty)
                          _buildCharactersSection(context, detail),
                        if (detail.note.isNotEmpty)
                          _buildNoteSection(context, detail),
                        if (detail.usedInStrings.isNotEmpty)
                          _buildUsedInStrings(context, detail),
                        if (detail.loadingNearArtists ||
                            detail.nearArtists.isNotEmpty)
                          _buildNearArtists(context, detail),
                      ],
                    ),
                  ),
                ),
                _buildFooter(context, detail),
              ],
            ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final headerContent = Row(
      spacing: 8,
      children: [
        const _CodexSmallMark(),
        Text(
          l10n.codex_sourceName,
          style: UiText.sans(14, weight: FontWeight.w700, color: c.ink),
        ),
        const Spacer(),
        if (widget.onCollapse != null)
          UiIconBox(
            glyph: UiGlyphs.doubleRight,
            glyphSize: 15,
            tooltip: l10n.online_inspector,
            onTap: widget.onCollapse,
          ),
      ],
    );
    return Column(
      children: [
        if (!widget.viewer)
          WindowHeader(
            minimumInlineWidth: 0,
            inlineDragWidth: 8,
            dragBackground: true,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: SizedBox(
              height: 61,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: WindowChromeScope.activeOf(context) ? 0 : 12,
                ),
                child: headerContent,
              ),
            ),
          ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  UiGlyph(UiGlyphs.panel, size: 26, color: c.faint),
                  Text(
                    l10n.codex_inspEmptyTitle,
                    textAlign: TextAlign.center,
                    style: UiText.sans(
                      13.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  Text(
                    l10n.codex_inspEmptyHint,
                    textAlign: TextAlign.center,
                    style: UiText.sans(12, color: c.muted, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    final idParts = detail.card.entryId.split('_');
    final shortId = idParts.length > 2
        ? idParts.sublist(idParts.length - 2).join('_')
        : detail.card.entryId;

    final row = Row(
      spacing: 7,
      children: [
        const _CodexSmallMark(),
        Text(
          detail.entryTypeLabel.isNotEmpty
              ? detail.entryTypeLabel
              : l10n.codex_typeCodex,
          style: UiText.sans(14, weight: FontWeight.w700, color: c.ink),
        ),
        Expanded(
          child: Text(
            shortId,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.mono(11, color: c.faint),
          ),
        ),
        if (detail.sourceUrl.isNotEmpty)
          UiIconBox(
            glyph: UiGlyphs.external,
            size: 28,
            glyphSize: 15,
            tooltip: l10n.codex_openOriginalSite,
            onTap: () => widget.actions.onOpenUrl(detail.sourceUrl),
          ),
        if (!widget.viewer && detail.media.isNotEmpty)
          UiIconBox(
            glyph: UiGlyphs.expand,
            size: 28,
            glyphSize: 14,
            tooltip: l10n.codex_viewLarge,
            onTap: widget.onOpenViewer,
          ),
      ],
    );
    if (widget.viewer) {
      return Container(
        height: 62,
        padding: const EdgeInsets.only(left: 16, right: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: row,
      );
    }
    return WindowHeader(
      minimumInlineWidth: 0,
      inlineDragWidth: 8,
      dragBackground: true,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: SizedBox(
        height: 61,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: WindowChromeScope.activeOf(context) ? 0 : 12,
          ),
          child: row,
        ),
      ),
    );
  }

  Widget _buildPreview(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    final media = detail.currentMedia;
    if (media == null) return const SizedBox.shrink();
    final provider = detail.showOriginal && media.original != null
        ? media.original
        : media.display ?? media.thumb;
    final hasMulti = detail.media.length > 1;
    final hasParsed = detail.parsedParams != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.zoomIn,
          child: GestureDetector(
            onTap: widget.onOpenViewer,
            child: Container(
              height: 270,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF0C0C0C),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (provider != null)
                    Center(
                      child: Image(
                        image: provider,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => UiGlyph(
                          UiGlyphs.image,
                          size: 28,
                          color: c.faint,
                        ),
                      ),
                    )
                  else
                    Center(
                      child: UiGlyph(UiGlyphs.image, size: 28, color: c.faint),
                    ),
                  if (hasMulti)
                    Positioned(
                      top: 7,
                      right: 7,
                      child: OnlineBadge(
                        text:
                            '${detail.activeMediaIndex + 1} / ${detail.media.length}',
                      ),
                    ),
                  if (hasMulti && detail.activeMediaIndex > 0)
                    Positioned(
                      left: 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _PreviewArrow(
                          glyph: UiGlyphs.chevronLeft,
                          onTap: () => widget.actions.onSelectMedia(
                            detail.activeMediaIndex - 1,
                          ),
                        ),
                      ),
                    ),
                  if (hasMulti &&
                      detail.activeMediaIndex < detail.media.length - 1)
                    Positioned(
                      right: 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _PreviewArrow(
                          glyph: UiGlyphs.chevronRight,
                          onTap: () => widget.actions.onSelectMedia(
                            detail.activeMediaIndex + 1,
                          ),
                        ),
                      ),
                    ),
                  // 底部悬浮胶囊条：[切原图] [读原图参数] ... [宽×高]（对齐原型 .pv-bar）
                  Positioned(
                    left: 7,
                    right: 7,
                    bottom: 7,
                    child: Row(
                      spacing: 5,
                      children: [
                        if (detail.currentHasOriginal) ...[
                          _OrigPill(
                            glyph: UiGlyphs.image,
                            label: detail.showOriginal
                                ? l10n.codex_showingOriginal
                                : l10n.codex_showOriginal,
                            active: detail.showOriginal,
                            onTap: () => widget.actions
                                .onShowOriginalChanged(!detail.showOriginal),
                          ),
                          _OrigPill(
                            key: const Key('codex-parse-original'),
                            glyph: UiGlyphs.spark,
                            label: detail.parsingOriginal
                                ? l10n.codex_parsingOriginal
                                : hasParsed
                                ? l10n.codex_parsedOriginalShort
                                : l10n.codex_parseOriginal,
                            active: hasParsed,
                            onTap: detail.parsingOriginal
                                ? null
                                : widget.actions.onParseOriginal,
                          ),
                        ] else
                          _OrigPill(
                            glyph: UiGlyphs.infoCircle,
                            label: l10n.codex_noOriginalShort,
                            muted: true,
                          ),
                        const Spacer(),
                        if (media.width > 0 && media.height > 0)
                          _OrigPill(
                            label: '${media.width}×${media.height}',
                            mono: true,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasMulti)
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: detail.media.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final m = detail.media[index];
                final active = index == detail.activeMediaIndex;
                return UiPressable(
                  onTap: () => widget.actions.onSelectMedia(index),
                  builder: (context, _) => Opacity(
                    opacity: active ? 1 : .68,
                    child: Container(
                      width: 42,
                      height: 42,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: active ? c.accent : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: m.thumb != null
                          ? Image(image: m.thumb!, fit: BoxFit.cover)
                          : const SizedBox.shrink(),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildTitleAndMeta(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Expanded(
              child: SelectableText(
                detail.card.title,
                style: UiText.sans(
                  15.5,
                  weight: FontWeight.w700,
                  color: c.ink,
                  height: 1.3,
                ),
              ),
            ),
            if (detail.isRepresentative)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: c.warn.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: c.warn.withValues(alpha: .4)),
                ),
                child: Text(
                  l10n.codex_repArtistBadge,
                  style: UiText.sans(
                    10.5,
                    weight: FontWeight.w600,
                    color: c.warn,
                  ),
                ),
              ),
            if (detail.card.isNew)
              Container(
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFD21F),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'NEW',
                  style: UiText.mono(
                    10,
                    weight: FontWeight.w700,
                    color: const Color(0xFF111111),
                  ),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 5,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (detail.card.bookTitle.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: c.evoBg,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  detail.card.bookTitle.replaceFirst('NovelAI ', ''),
                  style: UiText.sans(
                    10.5,
                    weight: FontWeight.w600,
                    color: c.evo,
                    height: 1.25,
                  ),
                ),
              ),
            if (detail.latestBatch.isNotEmpty)
              Text(
                detail.latestBatch,
                style: UiText.mono(11, color: c.muted),
              ),
            if (detail.card.characterCount > 0)
              UiMini(
                l10n.codex_charCountBadge(detail.card.characterCount),
                tone: UiMiniTone.accent,
              ),
            if (detail.card.isR18g)
              const UiMini('R18G', tone: UiMiniTone.error)
            else if (detail.card.isNsfw)
              const UiMini('NSFW', tone: UiMiniTone.warn),
            if (detail.credit.isNotEmpty) UiMini(detail.credit),
          ],
        ),
        if (detail.pathCrumbs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Wrap(
              spacing: 4,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 0; i < detail.pathCrumbs.length; i++) ...[
                  if (i > 0)
                    Text('›', style: UiText.sans(11, color: c.faint)),
                  UiPressable(
                    onTap: detail.pathCrumbs[i].pathKey == null
                        ? null
                        : () => widget.actions
                            .onPathSelected(detail.pathCrumbs[i].pathKey),
                    builder: (context, hover) => Text(
                      detail.pathCrumbs[i].label,
                      style: UiText.sans(
                        11,
                        color: hover ? c.accent : c.muted,
                      ).copyWith(
                        decoration: TextDecoration.underline,
                        decorationColor: hover ? c.accent : c.line,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStyleSummary(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    Widget stylePill(String label, String? pathKey) => UiPressable(
      onTap: pathKey == null
          ? null
          : () => widget.actions.onPathSelected(pathKey),
      builder: (context, hover) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: hover ? c.evo.withValues(alpha: .22) : c.evoBg,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: hover ? c.evo : c.evo.withValues(alpha: .25),
          ),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: FontWeight.w600,
            color: c.evo,
            height: 1.2,
          ),
        ),
      ),
    );

    return Container(
      key: const Key('codex-style-summary'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 5,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l10n.codex_styleLabel,
                style: UiText.sans(
                  11,
                  weight: FontWeight.w600,
                  color: c.faint,
                ),
              ),
              if (detail.styleParentName != null)
                stylePill(detail.styleParentName!, detail.styleParentPathKey),
              if (detail.styleParentName != null &&
                  detail.styleGroupName != null)
                Text('·', style: UiText.sans(11, color: c.faint)),
              if (detail.styleGroupName != null)
                stylePill(detail.styleGroupName!, detail.styleGroupPathKey),
              for (final tag in detail.styleTags.take(3))
                UiMini(tag, tone: UiMiniTone.accent),
            ],
          ),
          if (detail.styleGroupDesc.isNotEmpty)
            Text(
              detail.styleGroupDesc,
              style: UiText.sans(11.5, color: c.muted, height: 1.5),
            ),
        ],
      ),
    );
  }

  Widget _buildArtistStatsAndRank(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    final hasPost = detail.postCount != null && detail.postCount! > 0;
    final hasWeight = detail.medianWeight != null && detail.weightStringCount > 0;
    final showStatsRow = detail.card.isSingleArtist || hasPost || hasWeight;
    final rankInfo = detail.artistRank;

    Widget statTile({
      required String label,
      required String value,
      required String sub,
      Color? valueColor,
    }) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            label,
            style: UiText.sans(10.5, weight: FontWeight.w600, color: c.faint),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.mono(
              16,
              weight: FontWeight.w700,
              color: valueColor ?? c.ink,
              height: 1.25,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(10.5, color: c.faint),
          ),
        ],
      ),
    );

    Widget buildRankCard(CodexUiArtistRank info) {
      final r = info.rank;
      final (String verdict, Color toneColor) = switch (r) {
        null => (l10n.codex_rankUnrated, c.faint),
        1 => (l10n.codex_rankLike, c.ok),
        <= 10 => (l10n.codex_rankClose, c.accent),
        _ => (l10n.codex_rankUncertain, c.warn),
      };
      final basis = r == null
          ? l10n.codex_rankUnratedSub
          : r == 1
          ? l10n.codex_rankBasisExact
          : '${l10n.codex_rankBasisRanked(_formatCount(r), info.seenAs.isNotEmpty ? info.seenAs : '—')}'
                '${r > 10 ? l10n.codex_rankCaveat : ''}';
      final canJumpSample =
          r != null && info.sampleEntryKey.isNotEmpty && !info.isCurrentSample;

      return Container(
        key: const Key('codex-artist-rank'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 6,
              children: [
                Text(
                  l10n.codex_rankTitle,
                  style: UiText.sans(
                    11,
                    weight: FontWeight.w600,
                    color: c.muted,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: toneColor.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: toneColor.withValues(alpha: .35),
                    ),
                  ),
                  child: Text(
                    verdict,
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w700,
                      color: toneColor,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              basis,
              style: UiText.sans(11.5, color: c.muted, height: 1.48),
            ),
            if (canJumpSample)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: UiPressable(
                  key: const Key('codex-rank-sample-btn'),
                  onTap: () => widget.actions.onSelectEntry(info.sampleEntryKey),
                  builder: (context, hover) => Text(
                    info.sampleSourceLabel.isNotEmpty
                        ? l10n.codex_rankViewSample(info.sampleSourceLabel)
                        : l10n.codex_rankViewSamplePlain,
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w500,
                      color: c.accent,
                    ).copyWith(
                      decoration: hover ? TextDecoration.underline : null,
                      decorationColor: c.accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      key: const Key('codex-artist-stats'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        if (showStatsRow)
          Row(
            spacing: 7,
            children: [
              Expanded(
                child: statTile(
                  label: l10n.codex_statPosts,
                  value: hasPost ? _formatCount(detail.postCount!) : '—',
                  sub: l10n.codex_statPostsSub,
                  valueColor: hasPost ? c.ink : c.faint,
                ),
              ),
              Expanded(
                child: statTile(
                  label: l10n.codex_statWeight,
                  value: hasWeight ? _formatWeight(detail.medianWeight!) : '—',
                  sub: hasWeight
                      ? l10n.codex_statWeightSub(detail.weightStringCount)
                      : l10n.codex_statWeightNone,
                  valueColor: hasWeight ? c.accent : c.faint,
                ),
              ),
            ],
          ),
        if (rankInfo != null) buildRankCard(rankInfo),
      ],
    );
  }

  Widget _buildSpecimens(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          l10n.codex_specimensTitle(detail.specimens.length),
          style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
        ),
        // 带缩略图的跨来源标本卡条：直观对比各测试源画风，点击即切
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < detail.specimens.length; i++)
              () {
                final sp = detail.specimens[i];
                final shortLabel = _cleanSpecimenLabel(sp.label);
                return Tooltip(
                  message: sp.label,
                  child: UiPressable(
                    key: Key('codex-specimen-$i'),
                    onTap: () => widget.actions.onSelectEntry(sp.entryKey),
                    builder: (context, hover) => SizedBox(
                      width: 66,
                      child: Column(
                        spacing: 3,
                        children: [
                          Container(
                            width: 66,
                            height: 66,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: c.control,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: sp.active
                                    ? c.accent
                                    : (hover ? c.strong : c.line),
                                width: sp.active ? 2 : 1,
                              ),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (sp.thumb != null)
                                  Image(
                                    image: sp.thumb!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Center(
                                      child: UiGlyph(
                                        UiGlyphs.image,
                                        size: 16,
                                        color: c.faint,
                                      ),
                                    ),
                                  )
                                else
                                  Center(
                                    child: UiGlyph(
                                      UiGlyphs.image,
                                      size: 16,
                                      color: c.faint,
                                    ),
                                  ),
                                if (sp.hasOriginal)
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: c.ok,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.black.withValues(
                                            alpha: .65,
                                          ),
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            shortLabel.isNotEmpty ? shortLabel : sp.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: UiText.sans(
                              10.5,
                              weight: sp.active
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: sp.active
                                  ? c.accent
                                  : (hover ? c.ink : c.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }(),
          ],
        ),
      ],
    );
  }

  Widget _buildParsedParams(BuildContext context, OnlineParams params) {
    final c = context.ui;
    final l10n = context.l10n;
    final cells = <(String, String)>[
      if (params.width != null && params.height != null)
        ('Size', '${params.width} × ${params.height}'),
      if (params.seed != null) ('Seed', '${params.seed}'),
      if (params.sampler != null) ('Sampler', params.sampler!),
      if (params.steps != null || params.cfg != null)
        (
          'Steps · CFG',
          [
            if (params.steps != null) '${params.steps}',
            if (params.cfg != null) '${params.cfg}',
          ].join(' · '),
        ),
    ];
    if (params.model == null && cells.isEmpty) return const SizedBox.shrink();

    Widget cell(String k, String v) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: UiText.sans(10.5, color: c.faint)),
          Text(
            v,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.mono(11.5, weight: FontWeight.w500, color: c.ink),
          ),
        ],
      ),
    );

    return Column(
      key: const Key('codex-parsed-params'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_capOriginalPng,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            UiMini(l10n.codex_parsedOriginalShort, tone: UiMiniTone.ok),
          ],
        ),
        if (params.model != null) cell('Model', params.model!),
        for (var i = 0; i < cells.length; i += 2)
          Row(
            spacing: 6,
            children: [
              Expanded(child: cell(cells[i].$1, cells[i].$2)),
              Expanded(
                child: i + 1 < cells.length
                    ? cell(cells[i + 1].$1, cells[i + 1].$2)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildPromptSection(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    final selected = detail.selectedTokens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_promptTitle,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            const Spacer(),
            UiSeg<CodexUiFormat>(
              values: const [CodexUiFormat.nai, CodexUiFormat.sd],
              selected: widget.codex.promptFormat == CodexUiFormat.sd
                  ? CodexUiFormat.sd
                  : CodexUiFormat.nai,
              labelOf: (v) => v == CodexUiFormat.nai ? 'NAI' : 'SD',
              onChanged: widget.actions.onPromptFormatChanged,
            ),
            Tooltip(
              message: l10n.codex_tagZhToggle,
              child: UiPressable(
                key: const Key('codex-tag-zh-btn'),
                onTap: () =>
                    widget.actions.onShowTagZhChanged(!widget.codex.showTagZh),
                builder: (context, hover) => Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.codex.showTagZh
                        ? c.accent.withValues(alpha: .11)
                        : (hover ? c.hover : c.raised),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: widget.codex.showTagZh
                          ? c.accent.withValues(alpha: .6)
                          : c.line,
                    ),
                  ),
                  child: Text(
                    l10n.codex_tagZhShort,
                    style: UiText.sans(
                      11,
                      weight: widget.codex.showTagZh
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: widget.codex.showTagZh ? c.accent : c.ink,
                    ),
                  ),
                ),
              ),
            ),
            UiIconBox(
              key: const Key('codex-insp-copy'),
              glyph: UiGlyphs.copy,
              size: 22,
              glyphSize: 13,
              tooltip: l10n.online_copyPrompt,
              onTap: detail.promptDisplay.isEmpty
                  ? null
                  : () => widget.actions.onCopyText(detail.promptDisplay),
            ),
          ],
        ),
        // 连续内联文本流分词盒（对齐原型 .ptxt + .tok-w，不再是一坨厚方块）
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: c.raised,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.line),
          ),
          child: detail.tokens.isEmpty
              ? Text(
                  l10n.online_noPrompt,
                  style: UiText.sans(12, color: c.faint),
                )
              : Text.rich(
                  TextSpan(
                    style: UiText.mono(12, color: c.ink, height: 1.65),
                    children: [
                      for (var i = 0; i < detail.tokens.length; i++)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: _InlineTokenSpan(
                            tok: detail.tokens[i],
                            showZh: widget.codex.showTagZh,
                            trailingComma: i < detail.tokens.length - 1,
                            onTap: () => widget.actions
                                .onToggleToken(detail.tokens[i].index),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        if (selected.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: c.accent.withValues(alpha: .32)),
            ),
            child: Row(
              spacing: 6,
              children: [
                Expanded(
                  child: Text(
                    l10n.codex_tokenSelectedBar(selected.length),
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ),
                UiBtn(
                  size: UiBtnSize.small,
                  onTap: () => widget.actions.onCopyText(
                    selected.map((t) => t.display).join(', '),
                  ),
                  children: [Text(l10n.codex_copySelected)],
                ),
                UiBtn(
                  size: UiBtnSize.small,
                  tone: UiBtnTone.accent,
                  onTap: () => widget.actions.onAddTokensToRelay(
                    selected.map((t) => t.raw).toList(growable: false),
                  ),
                  children: [Text(l10n.codex_relaySelected)],
                ),
                UiIconBox(
                  glyph: UiGlyphs.close,
                  size: 20,
                  glyphSize: 12,
                  onTap: widget.actions.onClearTokens,
                ),
              ],
            ),
          )
        else if (detail.tokens.isNotEmpty)
          Text(
            l10n.codex_promptTip,
            style: UiText.sans(11, color: c.faint),
          ),
      ],
    );
  }

  Widget _buildNegativeSection(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_negativeTitle,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            const Spacer(),
            UiPressable(
              onTap: () => setState(() => _negExpanded = !_negExpanded),
              builder: (context, hover) => Text(
                _negExpanded ? l10n.common_collapse : l10n.common_expand,
                style: UiText.sans(11, color: hover ? c.ink : c.faint),
              ),
            ),
            UiIconBox(
              glyph: UiGlyphs.copy,
              size: 22,
              glyphSize: 13,
              tooltip: l10n.common_copy,
              onTap: () => widget.actions.onCopyText(detail.negative),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: c.raised,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.line),
          ),
          child: _negExpanded
              ? SelectableText(
                  detail.negative,
                  style: UiText.mono(12, color: c.muted, height: 1.6),
                )
              : Text(
                  detail.negative,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.mono(12, color: c.muted, height: 1.6),
                ),
        ),
      ],
    );
  }

  Widget _buildCharactersSection(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_charactersTitle(detail.characters.length),
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            UiMini(
              l10n.codex_charCountBadge(detail.characters.length),
              tone: UiMiniTone.accent,
            ),
          ],
        ),
        for (final ch in detail.characters)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    UiGlyph(UiGlyphs.user, size: 12, color: c.muted),
                    Expanded(
                      child: Text(
                        ch.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.copy,
                      size: 20,
                      glyphSize: 12,
                      onTap: () => widget.actions.onCopyText(ch.prompt),
                    ),
                  ],
                ),
                SelectableText(
                  ch.prompt,
                  style: UiText.mono(11, color: c.ink, height: 1.5),
                ),
                if (ch.negative.isNotEmpty)
                  SelectableText(
                    '${l10n.codex_relayNegShort}：${ch.negative}',
                    style: UiText.mono(11, color: c.faint, height: 1.45),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildNoteSection(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    final isLong =
        detail.note.length > 160 || '\n'.allMatches(detail.note).length >= 4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_noteTitle,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            const Spacer(),
            if (isLong)
              UiPressable(
                onTap: () => setState(() => _noteExpanded = !_noteExpanded),
                builder: (context, hover) => Text(
                  _noteExpanded ? l10n.common_collapse : l10n.common_expand,
                  style: UiText.sans(11, color: hover ? c.ink : c.faint),
                ),
              ),
            UiIconBox(
              glyph: UiGlyphs.copy,
              size: 20,
              glyphSize: 12,
              tooltip: l10n.common_copy,
              onTap: () => widget.actions.onCopyText(detail.note),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: c.raised,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.line),
          ),
          child: _noteExpanded || !isLong
              ? SelectableText(
                  detail.note,
                  style: UiText.sans(11.5, color: c.muted, height: 1.55),
                )
              : Text(
                  detail.note,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11.5, color: c.muted, height: 1.55),
                ),
        ),
      ],
    );
  }

  Widget _buildUsedInStrings(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    const collapsedLimit = 4;
    final total = detail.usedInStrings.length;
    final items = _stringsExpanded
        ? detail.usedInStrings
        : detail.usedInStrings.take(collapsedLimit).toList();
    return Column(
      key: const Key('codex-used-in-strings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_usedInStringsTitle(total),
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            const Spacer(),
            if (total > collapsedLimit && _stringsExpanded)
              UiPressable(
                onTap: () => setState(() => _stringsExpanded = false),
                builder: (context, hover) => Text(
                  l10n.common_collapse,
                  style: UiText.sans(11, color: hover ? c.ink : c.faint),
                ),
              ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 5,
          children: [
            for (final ref in items)
              UiPressable(
                onTap: () =>
                    widget.actions.onJumpToEntry(ref.codexId, ref.entryId),
                builder: (context, hover) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.raised,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: hover ? c.accent : c.line),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      Container(
                        width: 34,
                        height: 44,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: c.control,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: ref.thumb != null
                            ? Image(image: ref.thumb!, fit: BoxFit.cover)
                            : const SizedBox.shrink(),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Row(
                              spacing: 5,
                              children: [
                                Expanded(
                                  child: Text(
                                    ref.title.isNotEmpty
                                        ? ref.title
                                        : ref.bookTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      12,
                                      weight: FontWeight.w600,
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                                UiMini(
                                  '${_formatWeight(ref.weight)}×',
                                  tone: ref.weight < 1.0
                                      ? UiMiniTone.plain
                                      : UiMiniTone.accent,
                                ),
                              ],
                            ),
                            Text(
                              '${l10n.codex_membersCount(ref.memberCount)} · ${ref.bookTitle.replaceFirst('NovelAI ', '')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(10.5, color: c.faint),
                            ),
                          ],
                        ),
                      ),
                      UiGlyph(UiGlyphs.chevronRight, size: 14, color: c.faint),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (total > collapsedLimit)
          UiBtn(
            key: const Key('codex-strings-toggle'),
            size: UiBtnSize.small,
            expand: true,
            onTap: () => setState(() => _stringsExpanded = !_stringsExpanded),
            children: [
              Text(
                _stringsExpanded
                    ? l10n.common_collapse
                    : l10n.codex_expandAllCount(total),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildNearArtists(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    const collapsedLimit = 6;
    final total = detail.nearArtists.length;
    final items = _nearExpanded
        ? detail.nearArtists
        : detail.nearArtists.take(collapsedLimit).toList();
    return Column(
      key: const Key('codex-near-artists'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              l10n.codex_nearArtistsTitle,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            if (total > 0) UiMini('$total'),
            const Spacer(),
            if (total > collapsedLimit && _nearExpanded)
              UiPressable(
                onTap: () => setState(() => _nearExpanded = false),
                builder: (context, hover) => Text(
                  l10n.common_collapse,
                  style: UiText.sans(11, color: hover ? c.ink : c.faint),
                ),
              ),
          ],
        ),
        if (detail.loadingNearArtists && items.isEmpty)
          Text(
            l10n.codex_loadingNear,
            style: UiText.sans(11.5, color: c.faint),
          )
        else ...[
          // 3 列相似画师卡片网格（默认 3×2，可展开至全部最多 20 位）
          Column(
            spacing: 6,
            children: [
              for (var row = 0; row < items.length; row += 3)
                Row(
                  spacing: 6,
                  children: [
                    for (var col = 0; col < 3; col++)
                      Expanded(
                        child: row + col < items.length
                            ? _NearArtistCard(
                                near: items[row + col],
                                onTap: () => widget.actions.onJumpToEntry(
                                  'artist_nai5_personal',
                                  items[row + col].entryId,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
            ],
          ),
          if (total > collapsedLimit)
            UiBtn(
              key: const Key('codex-near-toggle'),
              size: UiBtnSize.small,
              expand: true,
              onTap: () => setState(() => _nearExpanded = !_nearExpanded),
              children: [
                Text(
                  _nearExpanded
                      ? l10n.common_collapse
                      : l10n.codex_expandAllCount(total),
                ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _buildFooter(BuildContext context, CodexUiDetail detail) {
    final c = context.ui;
    final l10n = context.l10n;
    final key = detail.card.key;
    final fav = detail.card.favorited;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          // 无缝分体蓝色发送主按钮（对齐原型）
          Builder(
            builder: (ctx) => Container(
              height: 36,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: c.brand,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: UiPressable(
                      key: const Key('codex-insp-send'),
                      onTap: () {
                        final box = ctx.findRenderObject()! as RenderBox;
                        widget.onRequestSend(
                          key,
                          UiPopoverAnchor(
                            box.localToGlobal(const Offset(0, -10)),
                            alignBottom: true,
                            alignRight: true,
                          ),
                        );
                      },
                      builder: (context, hover) => Container(
                        color: hover
                            ? Colors.white.withValues(alpha: .08)
                            : Colors.transparent,
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 6,
                          children: [
                            const UiGlyph(
                              UiGlyphs.send,
                              size: 15,
                              color: Colors.white,
                            ),
                            Text(
                              detail.card.isSingleArtist
                                  ? l10n.codex_relayAppendGen
                                  : l10n.online_send,
                              style: UiText.sans(
                                13.5,
                                weight: FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    color: Colors.white.withValues(alpha: .28),
                  ),
                  UiPressable(
                    key: const Key('codex-insp-send-more'),
                    onTap: () {
                      final box = ctx.findRenderObject()! as RenderBox;
                      widget.onChooseSend(
                        key,
                        UiPopoverAnchor(
                          box.localToGlobal(Offset(box.size.width, -10)),
                          alignBottom: true,
                          alignRight: true,
                        ),
                      );
                    },
                    builder: (context, hover) => Container(
                      width: 34,
                      color: hover
                          ? Colors.white.withValues(alpha: .08)
                          : Colors.transparent,
                      alignment: Alignment.center,
                      child: const UiGlyph(
                        UiGlyphs.chevronDown,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 3 等宽操作按钮（收藏 / 中转站 / 下原图，对齐原型 .g3）
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: UiBtn(
                  key: const Key('codex-insp-fav'),
                  expand: true,
                  color: fav ? c.fav : null,
                  onTap: () => widget.actions.onToggleFavorite(key),
                  children: [
                    UiGlyph(
                      UiGlyphs.heartLib,
                      size: 14,
                      filled: fav,
                      color: fav ? c.fav : null,
                    ),
                    Flexible(
                      child: Text(
                        fav ? l10n.online_favorited : l10n.online_favorite,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: UiBtn(
                  key: const Key('codex-insp-relay'),
                  expand: true,
                  onTap: () => widget.actions.onAddToRelay(
                    key,
                    alsoAddToPlan: false,
                  ),
                  children: [
                    const UiGlyph(UiGlyphs.inbox, size: 14),
                    Flexible(
                      child: Text(
                        l10n.codex_addToRelay,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: detail.currentHasOriginal
                      ? l10n.codex_downloadOriginal
                      : l10n.codex_downloadPreview,
                  child: UiBtn(
                    expand: true,
                    onTap: detail.media.isEmpty
                        ? null
                        : () => widget.actions.onDownloadEntry(
                            key,
                            original: detail.currentHasOriginal,
                            mediaIndex: detail.activeMediaIndex,
                          ),
                    children: [
                      const UiGlyph(UiGlyphs.download, size: 14),
                      Flexible(
                        child: Text(
                          detail.currentHasOriginal
                              ? l10n.codex_downloadOrigShort
                              : l10n.codex_downloadShort,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CodexSmallMark extends StatelessWidget {
  const _CodexSmallMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6F5CF2), Color(0xFF9353D3)],
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '典',
        style: UiText.sans(11, weight: FontWeight.w700, color: Colors.white),
      ),
    );
  }
}

class _PreviewArrow extends StatelessWidget {
  const _PreviewArrow({required this.glyph, required this.onTap});
  final String glyph;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: hover ? 1 : .9),
          shape: BoxShape.circle,
          boxShadow: const [
            BoxShadow(
              color: Color(0x4D000000),
              blurRadius: 4,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: UiGlyph(
          glyph,
          size: 15,
          strokeWidth: 2.3,
          color: const Color(0xFF111111),
        ),
      ),
    );
  }
}

class _OrigPill extends StatelessWidget {
  const _OrigPill({
    super.key,
    required this.label,
    this.glyph,
    this.active = false,
    this.muted = false,
    this.mono = false,
    this.onTap,
  });

  final String label;
  final String? glyph;
  final bool active;
  final bool muted;
  final bool mono;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bg = active ? c.ok : const Color(0xC70F0F0F);
    final fg = active ? const Color(0xFF062113) : Colors.white;
    final body = Opacity(
      opacity: muted ? .68 : 1,
      child: Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active
                ? Colors.transparent
                : Colors.white.withValues(alpha: .16),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (glyph != null) UiGlyph(glyph!, size: 12, color: fg),
            Text(
              label,
              style: mono
                  ? UiText.mono(10.5, weight: FontWeight.w600, color: fg)
                  : UiText.sans(11, weight: FontWeight.w600, color: fg),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return body;
    return UiPressable(onTap: onTap, builder: (_, _) => body);
  }
}

class _InlineTokenSpan extends StatelessWidget {
  const _InlineTokenSpan({
    required this.tok,
    required this.showZh,
    required this.trailingComma,
    required this.onTap,
  });

  final CodexUiToken tok;
  final bool showZh;
  final bool trailingComma;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final (Color? bg, Color fg, FontWeight weight) = switch (tok.tone) {
      CodexUiTokenTone.artist => (null, c.accent, FontWeight.w500),
      CodexUiTokenTone.up => (c.weightUp, c.weightUpInk, FontWeight.w500),
      CodexUiTokenTone.down => (c.weightDown, c.weightDownInk, FontWeight.w500),
      CodexUiTokenTone.negative => (c.weightNeg, c.weightNegInk, FontWeight.w500),
      CodexUiTokenTone.plain => (null, c.ink, FontWeight.w400),
    };
    final hasZh = showZh && tok.zh != null && tok.zh!.isNotEmpty;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: UiPressable(
            key: Key('codex-token-${tok.index}'),
            onTap: onTap,
            builder: (context, hover) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
              decoration: BoxDecoration(
                color: tok.selected
                    ? c.accent.withValues(alpha: .26)
                    : (hover
                          ? c.accent.withValues(alpha: .14)
                          : (bg ?? Colors.transparent)),
                borderRadius: BorderRadius.circular(4),
                border: tok.selected
                    ? Border.all(color: c.accent, width: 1)
                    : null,
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: tok.display,
                      style: UiText.mono(
                        12,
                        weight: weight,
                        color: fg,
                        height: 1.45,
                      ),
                    ),
                    if (hasZh) ...[
                      const TextSpan(text: ' '),
                      TextSpan(
                        text: tok.zh,
                        style: UiText.sans(
                          10.5,
                          color: c.faint,
                          height: 1.45,
                        ).copyWith(
                          decoration: TextDecoration.underline,
                          decorationStyle: TextDecorationStyle.dotted,
                          decorationColor: c.strong,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (trailingComma)
          Text(', ', style: UiText.mono(12, color: c.faint, height: 1.45)),
      ],
    );
  }
}

class _NearArtistCard extends StatelessWidget {
  const _NearArtistCard({required this.near, required this.onTap});

  final CodexUiNearArtist near;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: hover ? c.accent : c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 82,
              color: c.control,
              child: near.thumb != null
                  ? Image(image: near.thumb!, fit: BoxFit.cover)
                  : const SizedBox.shrink(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    near.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  if (near.groupName.isNotEmpty)
                    Text(
                      near.groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(10, color: c.faint),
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
