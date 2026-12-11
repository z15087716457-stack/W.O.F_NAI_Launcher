import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'text_studio_contract.dart';

/// 右侧参数面板内的「沉浸声场」混音与自定义音频管理区。
///
/// 严格纯 Flutter 实现（零 Riverpod / 零平台插件依赖），不污染主对话画布与底部输入框。
class TextStudioSoundscapePanel extends StatefulWidget {
  const TextStudioSoundscapePanel({
    super.key,
    required this.story,
    required this.state,
    this.effectiveAudioEntries,
    this.generalAssets,
    required this.actions,
  });

  final TextStory story;
  final TextSoundscapeLiveState state;
  final List<TextCustomAudioEntry>? effectiveAudioEntries;
  final TextGeneralAssetPool? generalAssets;
  final TextStudioActions actions;

  @override
  State<TextStudioSoundscapePanel> createState() =>
      _TextStudioSoundscapePanelState();
}

class _TextStudioSoundscapePanelState extends State<TextStudioSoundscapePanel> {
  var _libraryExpanded = false;
  var _customExpanded = false;
  var _browseAmb = true;
  TextSoundCategory _ambCat = TextSoundCategory.nature;
  TextSoundCategory _sfxCat = TextSoundCategory.room;
  TextAudioFilter _previewFilter = TextAudioFilter.none;

  Future<void> _editCustomNote(TextCustomAudioEntry entry) async {
    final c = context.ui;
    final ctrl = TextEditingController(text: entry.note);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.raised,
        title: Text(
          '音频用途备注 · ${entry.name}',
          style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(
                '填写简短用途（如「关键回忆八音盒」「主角专属异象铺底」），GM 将按此备注通过 ${entry.customRef} 在恰当时机调用。',
                style: UiText.sans(11, color: c.muted, height: 1.45),
              ),
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 80,
                style: UiText.sans(12, color: c.ink),
                decoration: InputDecoration(
                  hintText: '可选用途说明…',
                  hintStyle: UiText.sans(12, color: c.faint),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null) {
      widget.actions.onUpdateCustomAudioNote?.call(entry.id, saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final st = widget.state;
    final layers = st.activeLayers;
    final activeBgm = st.activeBgm;
    final customEntries =
        widget.effectiveAudioEntries ?? widget.story.customAudioEntries;
    final bgmEntries = customEntries
        .where((e) => e.isBgm)
        .toList(growable: false);
    final activeIds = {for (final l in layers) l.id};
    final activeTotal = layers.length + (activeBgm != null ? 1 : 0);

    return Container(
      key: const Key('text-studio-soundscape-params-card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          // 标题 + 活跃轨数 + 设定集曲库入口 + 一键静音 + 全部淡出
          Row(
            children: [
              Icon(
                st.muted
                    ? Icons.volume_off_rounded
                    : (activeTotal > 0
                          ? Icons.graphic_eq_rounded
                          : Icons.volume_up_rounded),
                size: 14,
                color: st.muted
                    ? c.faint
                    : (activeTotal > 0 ? c.accent : c.muted),
              ),
              const SizedBox(width: 6),
              Text(
                '沉浸声场',
                style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
                decoration: BoxDecoration(
                  color: activeTotal > 0 && !st.muted
                      ? c.accent.withValues(alpha: .14)
                      : c.control,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  st.muted
                      ? '已静音'
                      : (activeTotal == 0
                            ? '静默'
                            : (activeBgm != null && layers.isNotEmpty
                                  ? 'BGM + ${layers.length} 轨'
                                  : (activeBgm != null
                                        ? 'BGM 播放中'
                                        : '${layers.length} 轨'))),
                  style: UiText.mono(
                    10,
                    color: activeTotal > 0 && !st.muted ? c.accent : c.faint,
                  ),
                ),
              ),
              const Spacer(),
              if (activeTotal > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _SoundMiniButton(
                    key: const Key('text-studio-soundscape-fade-all-btn'),
                    label: '全部淡出',
                    onTap: () => widget.actions.onSoundscapeFadeAll?.call(),
                  ),
                ),
              if (widget.actions.onOpenCodexSection != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _SoundMiniButton(
                    key: const Key('text-studio-soundscape-open-codex-btn'),
                    label: '管理曲库 →',
                    onTap: () => widget.actions.onOpenCodexSection?.call(
                      'story:${widget.story.id}:audio',
                    ),
                  ),
                ),
              Tooltip(
                message: st.muted ? '恢复声音' : '一键全局静音',
                child: _SoundIconButton(
                  key: const Key('text-studio-soundscape-mute-btn'),
                  icon: st.muted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  active: st.muted,
                  danger: st.muted,
                  onTap: () =>
                      widget.actions.onSoundscapeSetMuted?.call(!st.muted),
                ),
              ),
            ],
          ),

          // 统一三轨总线音量滑条（与设定集「音乐与音频」双向实时同步，单一数据源）
          _SoundBusSlider(
            key: const Key('text-studio-soundscape-bgm-slider'),
            label: 'BGM',
            value: st.bgmVolume,
            muted: st.muted,
            onChanged: (v) => widget.actions.onSoundscapeSetBgmVolume?.call(v),
          ),
          _SoundBusSlider(
            key: const Key('text-studio-soundscape-amb-slider'),
            label: '环境音',
            value: st.ambVolume,
            muted: st.muted,
            onChanged: (v) => widget.actions.onSoundscapeSetAmbVolume?.call(v),
          ),
          _SoundBusSlider(
            key: const Key('text-studio-soundscape-sfx-slider'),
            label: '音效',
            value: st.sfxVolume,
            muted: st.muted,
            onChanged: (v) => widget.actions.onSoundscapeSetSfxVolume?.call(v),
          ),

          // 单轨 BGM 配乐速览（当前播放或快速切歌）
          if (activeBgm != null || bgmEntries.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: activeBgm != null
                      ? c.accent.withValues(alpha: .35)
                      : c.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.music_note_rounded,
                        size: 13,
                        color: activeBgm != null ? c.accent : c.faint,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          activeBgm != null
                              ? TextSoundscapeCatalog.labelFor(
                                  activeBgm.id,
                                  customEntries: customEntries,
                                )
                              : 'BGM 就绪 (${bgmEntries.length} 首)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            11,
                            weight: activeBgm != null
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: activeBgm != null ? c.ink : c.muted,
                          ),
                        ),
                      ),
                      if (activeBgm != null)
                        _SoundMiniButton(
                          label: '■ 停止',
                          onTap: () =>
                              widget.actions.onSoundscapeStopBgm?.call(),
                        ),
                    ],
                  ),
                  if (bgmEntries.isNotEmpty)
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final track in bgmEntries)
                          _TrackPadButton(
                            label: track.name,
                            active: activeBgm?.id == track.customRef,
                            onTap: () => widget.actions.onSoundscapePlayBgm
                                ?.call(track.customRef),
                          ),
                      ],
                    ),
                ],
              ),
            ),

          // 当前活跃持续声层
          if (layers.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.border),
              ),
              child: Text(
                '当前无环境音 · 剧情流式演出时将自动混音，也可在下方手动叠轨试听',
                style: UiText.sans(10.5, color: c.faint, height: 1.4),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                for (final layer in layers)
                  _ActiveLayerRow(
                    layer: layer,
                    label: TextSoundscapeCatalog.labelFor(
                      layer.id,
                      customEntries: customEntries,
                      builtinOverrides:
                          widget.generalAssets?.builtinSoundOverrides ??
                          const {},
                    ),
                    isCustom: TextSoundscapeCatalog.isCustomId(layer.id),
                    onVolumeChanged: (v) => widget.actions
                        .onSoundscapeSetLayerVol
                        ?.call(layer.id, v),
                    onStop: () =>
                        widget.actions.onSoundscapeStopLayer?.call(layer.id),
                  ),
              ],
            ),

          Divider(height: 1, color: c.border),

          // 折叠 1：内置全量声库快速叠轨 / 试听
          _CollapsibleSectionHeader(
            key: const Key('text-studio-soundscape-library-toggle'),
            title: '基础声库试听与叠轨',
            trailingText:
                '${_visibleAmbSounds.length + _visibleSfxSounds.length} 轨',
            expanded: _libraryExpanded,
            onTap: () => setState(() => _libraryExpanded = !_libraryExpanded),
          ),
          if (_libraryExpanded) _buildLibraryBrowser(c, activeIds),

          // 折叠 2：剧本及继承自定义音频
          _CollapsibleSectionHeader(
            key: const Key('text-studio-soundscape-custom-toggle'),
            title: '可用音频资产 (custom:*)',
            trailingText: customEntries.isEmpty
                ? '未导入'
                : '${customEntries.length} 轨',
            expanded: _customExpanded,
            onTap: () => setState(() => _customExpanded = !_customExpanded),
          ),
          if (_customExpanded)
            _buildCustomAudioSection(c, customEntries, activeIds, activeBgm),
        ],
      ),
    );
  }

  Map<String, TextBaseSoundOverride> get _builtinOverrides =>
      widget.generalAssets?.builtinSoundOverrides ?? const {};

  List<TextSoundAssetSpec> get _visibleAmbSounds => kTextBuiltinAmbSounds
      .where((e) => !(_builtinOverrides[e.id]?.hidden ?? false))
      .toList(growable: false);

  List<TextSoundAssetSpec> get _visibleSfxSounds => kTextBuiltinSfxSounds
      .where((e) => !(_builtinOverrides[e.id]?.hidden ?? false))
      .toList(growable: false);

  Widget _buildLibraryBrowser(UiColors c, Set<String> activeIds) {
    final cats = _browseAmb
        ? const [
            TextSoundCategory.nature,
            TextSoundCategory.indoor,
            TextSoundCategory.urban,
            TextSoundCategory.tension,
          ]
        : const [
            TextSoundCategory.room,
            TextSoundCategory.props,
            TextSoundCategory.horror,
            TextSoundCategory.action,
            TextSoundCategory.tech,
            TextSoundCategory.check,
          ];
    final ambSounds = _visibleAmbSounds;
    final sfxSounds = _visibleSfxSounds;
    final items = _browseAmb
        ? ambSounds.where((e) => e.category == _ambCat).toList()
        : sfxSounds.where((e) => e.category == _sfxCat).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        // 环境音 / 音效 切换
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: _ModeTabChip(
                label: '环境音 (${ambSounds.length})',
                selected: _browseAmb,
                onTap: () => setState(() => _browseAmb = true),
              ),
            ),
            Expanded(
              child: _ModeTabChip(
                label: '音效 (${sfxSounds.length})',
                selected: !_browseAmb,
                onTap: () => setState(() => _browseAmb = false),
              ),
            ),
          ],
        ),
        // 空间/DSP 滤镜预览选择
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final f in TextAudioFilter.values)
              _SmallPill(
                label: f.labelZh,
                selected: _previewFilter == f,
                accent: f != TextAudioFilter.none,
                onTap: () => setState(() => _previewFilter = f),
              ),
          ],
        ),
        // 题材分类筛选
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final cat in cats)
              _SmallPill(
                label: cat.labelZh,
                selected: _browseAmb ? _ambCat == cat : _sfxCat == cat,
                onTap: () => setState(() {
                  if (_browseAmb) {
                    _ambCat = cat;
                  } else {
                    _sfxCat = cat;
                  }
                }),
              ),
          ],
        ),
        // 音轨按钮网格
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final item in items)
              _TrackPadButton(
                label: TextSoundscapeCatalog.labelFor(
                  item.id,
                  builtinOverrides: _builtinOverrides,
                ),
                active: _browseAmb && activeIds.contains(item.id),
                onTap: () {
                  if (_browseAmb) {
                    widget.actions.onSoundscapeToggleAmbLayer?.call(
                      item.id,
                      vol: 0.58,
                      filter: _previewFilter,
                    );
                  } else {
                    widget.actions.onSoundscapePlaySfx?.call(
                      item.id,
                      vol: 0.85,
                      filter: _previewFilter,
                    );
                  }
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildCustomAudioSection(
    UiColors c,
    List<TextCustomAudioEntry> entries,
    Set<String> activeIds,
    TextSoundBgmState? activeBgm,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: const Key('text-studio-soundscape-import-custom-btn'),
            onTap: () => widget.actions.onImportCustomAudio?.call(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: c.strong),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  Icon(Icons.audio_file_outlined, size: 14, color: c.accent),
                  Flexible(
                    child: Text(
                      '导入音频 (.mp3/.ogg/.wav/.flac/.m4a)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11,
                        weight: FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (entries.isEmpty)
          Text(
            '可在设定集「音乐与音频」或此处导入曲目，GM 将通过 <bgm/> / <amb/> / <sfx/> 调用。',
            style: UiText.sans(10.5, color: c.faint, height: 1.45),
          )
        else
          for (final entry in entries)
            Builder(
              builder: (_) {
                final isInherited = TextWorldAssetRef.isScopedRef(
                  entry.fileName,
                );
                final sourceTag =
                    TextWorldAssetRef.parseGeneralRef(entry.fileName) != null
                    ? '通用'
                    : (isInherited ? '世界观' : null);
                final isBgmPlaying = activeBgm?.id == entry.customRef;
                return Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                  decoration: BoxDecoration(
                    color: c.bg,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 5,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 1,
                              children: [
                                Row(
                                  spacing: 5,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        entry.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiText.sans(
                                          11.5,
                                          weight: FontWeight.w600,
                                          color: c.ink,
                                        ),
                                      ),
                                    ),
                                    if (sourceTag != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4.5,
                                          vertical: 0.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.control,
                                          borderRadius: BorderRadius.circular(
                                            3.5,
                                          ),
                                        ),
                                        child: Text(
                                          sourceTag,
                                          style: UiText.sans(
                                            9.5,
                                            color: c.muted,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                Text(
                                  entry.note.isNotEmpty
                                      ? '${entry.customRef} · ${entry.note}'
                                      : entry.customRef,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.mono(10, color: c.evo),
                                ),
                              ],
                            ),
                          ),
                          if (!isInherited) ...[
                            _SoundIconButton(
                              icon: Icons.edit_outlined,
                              onTap: () => _editCustomNote(entry),
                            ),
                            _SoundIconButton(
                              icon: Icons.delete_outline_rounded,
                              danger: true,
                              onTap: () => widget.actions.onDeleteCustomAudio
                                  ?.call(entry.id),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        spacing: 5,
                        children: [
                          if (entry.isBgm)
                            _SoundMiniButton(
                              label: isBgmPlaying ? '■ 停止 BGM' : '♪ 播放 BGM',
                              accent: isBgmPlaying,
                              onTap: () => widget.actions.onSoundscapePlayBgm
                                  ?.call(entry.customRef),
                            )
                          else ...[
                            _SoundMiniButton(
                              label: '▶ 音效试听',
                              onTap: () =>
                                  widget.actions.onSoundscapePlaySfx?.call(
                                    entry.customRef,
                                    vol: 0.85,
                                    filter: _previewFilter,
                                  ),
                            ),
                            _SoundMiniButton(
                              label: activeIds.contains(entry.customRef)
                                  ? '■ 停轨'
                                  : '∞ 叠入环境音',
                              accent: activeIds.contains(entry.customRef),
                              onTap: () => widget
                                  .actions
                                  .onSoundscapeToggleAmbLayer
                                  ?.call(
                                    entry.customRef,
                                    vol: 0.58,
                                    filter: _previewFilter,
                                  ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
      ],
    );
  }
}

class _SoundBusSlider extends StatelessWidget {
  const _SoundBusSlider({
    super.key,
    required this.label,
    required this.value,
    required this.muted,
    required this.onChanged,
  });

  final String label;
  final double value;
  final bool muted;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      children: [
        SizedBox(
          width: 56,
          child: Text(
            label,
            style: UiText.sans(11, color: muted ? c.faint : c.muted),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              activeTrackColor: muted ? c.faint : c.accent,
              inactiveTrackColor: c.border,
              thumbColor: muted ? c.faint : c.ink,
            ),
            child: Slider(
              value: value.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            '${(value * 100).round()}%',
            textAlign: TextAlign.right,
            style: UiText.mono(10.5, color: muted ? c.faint : c.muted),
          ),
        ),
      ],
    );
  }
}

class _ActiveLayerRow extends StatelessWidget {
  const _ActiveLayerRow({
    required this.layer,
    required this.label,
    required this.isCustom,
    required this.onVolumeChanged,
    required this.onStop,
  });

  final TextSoundAmbLayer layer;
  final String label;
  final bool isCustom;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 4, 5),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.border),
      ),
      child: Row(
        spacing: 6,
        children: [
          SizedBox(
            width: 84,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11, weight: FontWeight.w600, color: c.ink),
                ),
                Wrap(
                  spacing: 3,
                  children: [
                    if (layer.filter != TextAudioFilter.none)
                      Text(
                        layer.filter.labelZh,
                        style: UiText.sans(9.5, color: c.accent),
                      ),
                    if (layer.pan.abs() > 0.05)
                      Text(
                        '${layer.pan < 0 ? "L" : "R"}${(layer.pan.abs() * 100).round()}%',
                        style: UiText.mono(9.5, color: c.warn),
                      ),
                    if (isCustom)
                      Text('自定义', style: UiText.sans(9.5, color: c.evo)),
                    if (layer.filter == TextAudioFilter.none &&
                        layer.pan.abs() <= 0.05 &&
                        !isCustom)
                      Text('原声', style: UiText.sans(9.5, color: c.faint)),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.0,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
                activeTrackColor: c.ink.withValues(alpha: .65),
                inactiveTrackColor: c.border,
                thumbColor: c.ink,
              ),
              child: Slider(
                value: layer.vol.clamp(0.05, 1.0),
                min: 0.05,
                max: 1.0,
                onChanged: onVolumeChanged,
              ),
            ),
          ),
          _SoundIconButton(
            icon: Icons.close_rounded,
            danger: true,
            onTap: onStop,
          ),
        ],
      ),
    );
  }
}

class _CollapsibleSectionHeader extends StatelessWidget {
  const _CollapsibleSectionHeader({
    super.key,
    required this.title,
    required this.trailingText,
    required this.expanded,
    required this.onTap,
  });

  final String title;
  final String trailingText;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(
                expanded
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_right_rounded,
                size: 15,
                color: c.muted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  style: UiText.sans(11, weight: FontWeight.w500, color: c.muted),
                ),
              ),
              Text(
                trailingText,
                style: UiText.mono(10, color: c.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeTabChip extends StatelessWidget {
  const _ModeTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.hover : c.bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? c.strong : c.border),
          ),
          child: Text(
            label,
            style: UiText.sans(
              11,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? c.ink : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallPill extends StatelessWidget {
  const _SmallPill({
    required this.label,
    required this.selected,
    this.accent = false,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: selected
                ? (accent ? c.accent.withValues(alpha: .15) : c.hover)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: selected
                  ? (accent ? c.accent.withValues(alpha: .45) : c.strong)
                  : c.border,
            ),
          ),
          child: Text(
            label,
            style: UiText.sans(
              10.5,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? (accent ? c.accent : c.ink) : c.faint,
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackPadButton extends StatelessWidget {
  const _TrackPadButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 4.5),
          decoration: BoxDecoration(
            color: active ? c.accent.withValues(alpha: .15) : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? c.accent.withValues(alpha: .48) : c.border,
            ),
          ),
          child: Text(
            label,
            style: UiText.sans(
              10.5,
              weight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? c.accent : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SoundMiniButton extends StatelessWidget {
  const _SoundMiniButton({
    super.key,
    required this.label,
    this.accent = false,
    required this.onTap,
  });

  final String label;
  final bool accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: accent ? c.accent.withValues(alpha: .14) : c.control,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: accent ? c.accent.withValues(alpha: .42) : c.border,
            ),
          ),
          child: Text(
            label,
            style: UiText.sans(
              10.5,
              weight: accent ? FontWeight.w600 : FontWeight.w400,
              color: accent ? c.accent : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SoundIconButton extends StatelessWidget {
  const _SoundIconButton({
    super.key,
    required this.icon,
    this.active = false,
    this.danger = false,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final color = active && danger
        ? c.error
        : (active ? c.accent : c.muted);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? (danger ? c.error.withValues(alpha: .12) : c.control)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
      ),
    );
  }
}
