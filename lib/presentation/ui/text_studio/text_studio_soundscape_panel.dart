import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../core/utils/localization_extension.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_menu.dart';

import 'rp_controls.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'sound_labels.dart';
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
  bool _open = true;
  // The banks share a single slot below the live mixer.
  bool? _builtIn;
  bool _ambient = true;
  TextSoundCategory _ambCat = TextSoundCategory.nature;
  TextSoundCategory _sfxCat = TextSoundCategory.room;
  TextAudioFilter _tint = TextAudioFilter.none;
  List<TextCustomAudioEntry> get _custom =>
      widget.effectiveAudioEntries ?? widget.story.customAudioEntries;
  Map<String, TextBaseSoundOverride> get _overrides =>
      widget.generalAssets?.builtinSoundOverrides ?? const {};
  static const _speaker = 'M3 9h4l5-4v14l-5-4H3z';

  String _name(String id) => studioSoundName(
    context,
    id,
    customEntries: _custom,
    builtinOverrides: _overrides,
  );
  String _colorName(TextAudioFilter filter) {
    final l = context.l10n;
    return switch (filter) {
      TextAudioFilter.none => l.rpFilterNatural,
      TextAudioFilter.muffled => l.rpFilterSoft,
      TextAudioFilter.radio => l.rpFilterRadio,
      TextAudioFilter.echo => l.rpFilterEcho,
    };
  }

  Future<void> _editCustomNote(TextCustomAudioEntry entry) async {
    final l = context.l10n;
    final reduce = studioDialogReduceAnimations(context);
    final ctrl = TextEditingController(text: entry.note);
    final saved = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        width: 410,
        title: l.rpSoundEdit,
        subtitle: entry.name,
        body: StudioTextField(
          controller: ctrl,
          minLines: 2,
          maxLines: 4,
          hint: l.rpSoundHint,
          autofocus: true,
        ),
        actions: [
          StudioDialogBtn(
            label: l.common_cancel,
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            label: l.common_save,
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          ),
        ],
      ),
    );
    disposeAfterStudioDialog([ctrl], reduceAnimations: reduce);
    if (saved != null && mounted) {
      widget.actions.onUpdateCustomAudioNote?.call(entry.id, saved);
    }
  }

  void _loop(String id) => widget.actions.onSoundscapeToggleAmbLayer?.call(
    id,
    vol: .58,
    filter: _tint,
  );
  void _once(String id) =>
      widget.actions.onSoundscapePlaySfx?.call(id, vol: .85, filter: _tint);

  Widget _filter() => RpSelector<TextAudioFilter>(
    label: context.l10n.rpAudioTint,
    options: TextAudioFilter.values,
    current: _tint,
    name: _colorName,
    select: (v) => setState(() => _tint = v),
  );

  Widget _bank({
    required bool sounds,
    required String label,
    required int count,
  }) {
    final on = _builtIn == sounds;
    return Expanded(
      child: UiBtn(
        key: Key(
          'text-studio-soundscape-${sounds ? "library" : "custom"}-toggle',
        ),
        size: UiBtnSize.small,
        tone: on ? UiBtnTone.normal : UiBtnTone.ghost,
        expand: true,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        tooltip: label,
        onTap: () => setState(() => _builtIn = on ? null : sounds),
        children: [
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          if (count > 0)
            Text('$count', style: UiText.mono(10.5, color: context.ui.muted)),
          UiGlyph(on ? UiGlyphs.chevronUp : UiGlyphs.chevronDown, size: 11),
        ],
      ),
    );
  }

  Widget _sounds(List<TextSoundAssetSpec> base, Set<String> active) {
    final c = context.ui;
    final l = context.l10n;
    final categories = {
      for (final spec in base)
        if (spec.isAmbience == _ambient) spec.category,
    };
    final preferred = _ambient ? _ambCat : _sfxCat;
    final group = categories.contains(preferred)
        ? preferred
        : categories.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        UiSegmented<bool>(
          values: const [true, false],
          selected: _ambient,
          expand: true,
          itemPadding: 5,
          labelOf: (amb) => amb ? l.rpAmbience : l.rpEffects,
          onChanged: (v) => setState(() => _ambient = v),
        ),
        if (group == null)
          Text(l.gwSoundEmpty, style: UiText.sans(12, color: c.muted))
        else ...[
          Row(
            children: [
              Expanded(
                flex: 3,
                child: RpSelector<TextSoundCategory>(
                  label: l.rpStageFilters,
                  options: categories.toList(),
                  current: group,
                  name: (group) => soundGroupName(context, group),
                  select: (v) => setState(() {
                    if (_ambient) {
                      _ambCat = v;
                    } else {
                      _sfxCat = v;
                    }
                  }),
                ),
              ),
              Expanded(flex: 2, child: _filter()),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in base.where((e) => e.category == group))
                UiBtn(
                  key: Key('rp-audio-${item.id}'),
                  size: UiBtnSize.small,
                  tone: UiBtnTone.normal,
                  color: active.contains(item.id) ? c.goldInk : c.ink,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  onTap: () => _ambient ? _loop(item.id) : _once(item.id),
                  children: [
                    UiGlyph(
                      active.contains(item.id) ? UiGlyphs.stop : UiGlyphs.play,
                      size: 11,
                    ),
                    Flexible(
                      child: Text(
                        _name(item.id),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _recording(TextCustomAudioEntry item, Set<String> active) {
    final c = context.ui;
    final l = context.l10n;
    final a = widget.actions;
    final id = item.customRef;
    final playing = active.contains(id);
    final linked = TextWorldAssetRef.isScopedRef(item.fileName);
    final group = TextWorldAssetRef.parseWorldRef(item.fileName);
    final kind = item.isBgm ? l.gwSoundLoop : l.rpEffects;
    final source = TextWorldAssetRef.parseGeneralRef(item.fileName) != null
        ? l.gwAssets
        : linked
        ? l.gwWorldBooks
        : l.rpAudioLocal;
    final summary = [
      kind,
      source,
      if (item.note.isNotEmpty) item.note,
    ].join(' · ');
    void play() {
      if (!item.isBgm) {
        _once(id);
      } else if (playing) {
        a.onSoundscapeStopBgm?.call();
      } else {
        a.onSoundscapePlayBgm?.call(id);
      }
    }

    return RpAssetLine(
      title: item.name,
      detail: summary,
      active: playing,
      leading: UiIconBox(
        key: Key('rp-track-play-${item.id}'),
        size: 30,
        glyph: playing && item.isBgm ? UiGlyphs.stop : UiGlyphs.play,
        tooltip: item.isBgm
            ? playing
                  ? l.rpStopSound
                  : l.rpAudioUse
            : l.gwSoundPreview,
        color: playing ? c.goldInk : c.muted,
        onTap: play,
      ),
      onTap: play,
      actions: [
        if (!item.isBgm)
          UiIconBox(
            key: Key('rp-track-loop-${item.id}'),
            glyph: playing ? UiGlyphs.stop : UiGlyphs.layers,
            color: playing ? c.goldInk : null,
            tooltip: playing ? l.rpStopSound : l.rpSoundStack,
            onTap: () => _loop(id),
          ),
      ],
      more: [
        if (!linked) ...[
          if (a.onUpdateCustomAudioNote != null)
            UiMenuItem(
              label: l.rpSoundEdit,
              glyph: UiGlyphs.pencil,
              onTap: () => _editCustomNote(item),
            ),
          if (a.onDeleteCustomAudio != null)
            UiMenuItem(
              label: l.common_delete,
              glyph: UiGlyphs.trash,
              danger: true,
              onTap: () async {
                if (await confirmStageRemoval(
                      context,
                      item.name,
                      audio: true,
                    ) &&
                    mounted) {
                  a.onDeleteCustomAudio!(item.id);
                }
              },
            ),
        ] else if (a.onOpenCodexSection != null)
          UiMenuItem(
            label: l.rpAudioDesk,
            glyph: UiGlyphs.external,
            onTap: () => a.onOpenCodexSection!(
              group != null ? 'group:${group.groupId}:audio' : 'general:audio',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final st = widget.state;
    final a = widget.actions;
    final c = context.ui;
    final bgm = st.activeBgm;
    final active = {
      if (bgm != null) bgm.id,
      for (final layer in st.activeLayers) layer.id,
    };
    final base = [
      for (final track in [...kTextBuiltinAmbSounds, ...kTextBuiltinSfxSounds])
        if (_overrides[track.id]?.hidden != true) track,
    ];
    return RpSection(
      key: const Key('text-studio-soundscape-params-card'),
      title: l.rpMixerTitle,
      summary: st.muted
          ? l.gwAudioMuted
          : active.isEmpty
          ? null
          : l.rpTrackCount(active.length),
      open: _open,
      toggle: () => setState(() => _open = !_open),
      actions: [
        if (a.onOpenCodexSection != null)
          UiIconBox(
            key: const Key('text-studio-soundscape-open-codex-btn'),
            glyph:
                'M9 17V5l11-2v12M9 9l11-2M9 17a3.5 3 0 110-.1M20 15a3.5 3 0 110-.1',
            tooltip: l.rpAudioDesk,
            onTap: () =>
                a.onOpenCodexSection!('story:${widget.story.id}:audio'),
          ),
        if (active.isNotEmpty)
          UiIconBox(
            key: const Key('text-studio-soundscape-fade-all-btn'),
            glyph: 'M3 5v14M8 7v10M13 9v6M18 11v2M21 12h.1',
            tooltip: l.rpFadeAudio,
            onTap: a.onSoundscapeFadeAll,
          ),
        UiIconBox(
          key: const Key('text-studio-soundscape-mute-btn'),
          glyph: st.muted
              ? '${_speaker}M16 9l6 6m0-6l-6 6'
              : '${_speaker}M16 8q4 4 0 8M19 5q7 7 0 14',
          tooltip: st.muted ? l.gwAudioWake : l.gwAudioMute,
          onTap: () => a.onSoundscapeSetMuted?.call(!st.muted),
        ),
      ],
      children: [
        RpAdjust(
          key: const Key('text-studio-soundscape-bgm-slider'),
          label: l.gwSoundLoop,
          value: st.bgmVolume,
          active: !st.muted,
          onChanged: (v) => a.onSoundscapeSetBgmVolume?.call(v),
        ),
        RpAdjust(
          key: const Key('text-studio-soundscape-amb-slider'),
          label: l.rpAmbience,
          value: st.ambVolume,
          active: !st.muted,
          onChanged: (v) => a.onSoundscapeSetAmbVolume?.call(v),
        ),
        RpAdjust(
          key: const Key('text-studio-soundscape-sfx-slider'),
          label: l.rpEffects,
          value: st.sfxVolume,
          active: !st.muted,
          onChanged: (v) => a.onSoundscapeSetSfxVolume?.call(v),
        ),
        if (active.isNotEmpty) ...[
          Divider(height: 1, color: c.border),
          if (bgm != null)
            Row(
              spacing: 8,
              children: [
                UiGlyph(UiGlyphs.play, size: 12, color: c.goldInk),
                Expanded(
                  child: Text(
                    _name(bgm.id),
                    style: UiText.sans(12, color: c.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                UiIconBox(
                  glyph: UiGlyphs.stop,
                  size: 24,
                  glyphSize: 13,
                  tooltip: l.rpStopSound,
                  onTap: a.onSoundscapeStopBgm,
                ),
              ],
            ),
          for (final layer in st.activeLayers)
            RpAdjust(
              key: Key('rp-mix-${layer.id}'),
              label: [
                _name(layer.id),
                if (layer.filter != TextAudioFilter.none)
                  _colorName(layer.filter),
                if (layer.pan.abs() > .05)
                  '${layer.pan < 0 ? "L" : "R"}${(layer.pan.abs() * 100).round()}%',
              ].join(' · '),
              value: layer.vol,
              active: !st.muted,
              onChanged: (v) => a.onSoundscapeSetLayerVol?.call(layer.id, v),
              trailing: UiIconBox(
                key: Key('rp-stop-${layer.id}'),
                glyph: UiGlyphs.stop,
                size: 24,
                glyphSize: 13,
                tooltip: l.rpStopSound,
                onTap: () => a.onSoundscapeStopLayer?.call(layer.id),
              ),
            ),
        ],
        Divider(height: 1, color: c.border),
        Row(
          spacing: 2,
          children: [
            _bank(sounds: true, label: l.rpAudioBase, count: base.length),
            _bank(sounds: false, label: l.rpAudioTracks, count: _custom.length),
          ],
        ),
        if (_builtIn == true) _sounds(base, active),
        if (_builtIn == false) ...[
          Row(
            children: [
              if (_custom.any((e) => !e.isBgm))
                Expanded(child: _filter())
              else
                const Spacer(),
              Flexible(
                flex: 2,
                child: UiBtn(
                  key: const Key('text-studio-soundscape-import-custom-btn'),
                  size: UiBtnSize.small,
                  onTap: a.onImportCustomAudio,
                  children: [
                    const UiGlyph(UiGlyphs.plus, size: 12),
                    Flexible(
                      child: Text(
                        l.gwSoundLoad,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          for (final entry in _custom) _recording(entry, active),
        ],
      ],
    );
  }
}
