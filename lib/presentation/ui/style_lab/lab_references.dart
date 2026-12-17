part of 'style_lab_page.dart';

enum _RefKind { precise, vibe, source }

extension _References on _SceneState {
  Widget references() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      if (spec.characterReferences || p.preciseReferences.isNotEmpty)
        referenceGroup(
          _RefKind.precise,
          l.drop_characterReference,
          p.preciseReferences.length,
          spec.characterReferences && !spec.isTurbo,
        ),
      if (spec.vibetransfer || p.vibeReferencesV4.isNotEmpty)
        referenceGroup(
          _RefKind.vibe,
          l.vibe_title,
          p.vibeReferencesV4.length,
          spec.vibetransfer && !p.hasEffectivePreciseReferences,
        ),
      referenceGroup(
        _RefKind.source,
        l.drop_img2img,
        p.sourceImage == null ? 0 : 1,
        true,
        last: true,
      ),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: txt(l.styleLabRefDropHint, 12, color: c.labSoft, lines: 2),
      ),
    ],
  );
  Widget referenceGroup(
    _RefKind kind,
    String title,
    int length,
    bool enabled, {
    bool last = false,
  }) {
    final add =
        enabled &&
        length < (kind == _RefKind.source ? 1 : ModelSpec.maxPreciseReferences);
    void insert(Uint8List data) {
      if (!mounted || !add) return;
      switch (kind) {
        case _RefKind.source:
          sourceEnabled = true;
          edit(p.copyWith(sourceImage: data));
        case _RefKind.precise:
          edit(
            p.copyWith(
              preciseReferences: [
                ...p.preciseReferences,
                PreciseReference(image: data, type: PreciseRefType.character),
              ],
            ),
          );
        case _RefKind.vibe:
          edit(
            p.copyWith(
              vibeReferencesV4: [
                ...p.vibeReferencesV4,
                VibeReference(
                  displayName: 'Vibe ${length + 1}',
                  vibeEncoding: '',
                  rawImageData: data,
                ),
              ],
            ),
          );
      }
    }

    Future<void> useCurrent() async {
      try {
        final img = widget.current!.image;
        insert(img.bytes ?? await File(img.path!).readAsBytes());
      } catch (_) {
        refresh(() => error = l.styleLabInvalid);
      }
    }

    final emptyHint = switch (kind) {
      _RefKind.precise => l.styleLabRefPreciseHint,
      _RefKind.vibe => l.styleLabRefVibeHint,
      _RefKind.source => l.styleLabRefSourceHint,
    };
    final content = Container(
      padding: EdgeInsets.only(bottom: last ? 4 : 15),
      decoration: last
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: c.labLine)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Row(
            spacing: 6,
            children: [
              Expanded(child: txt(title, 14, bold: true, lines: 2)),
              if (add && widget.current != null)
                button(
                  on: useCurrent,
                  text: l.styleLabCurrent,
                  font: 12,
                  height: 28,
                  color: c.labTint,
                ),
              if (add)
                button(
                  on: () async {
                    final bytes = await widget.pick();
                    if (bytes != null) insert(bytes);
                  },
                  icon: UiGlyphs.plus,
                  text: l.common_add,
                  height: 29,
                  font: 12,
                  selected: true,
                ),
            ],
          ),
          if (!enabled)
            txt(l.styleLabPaused, 12, color: c.labSoft, lines: 2)
          else if (length == 0)
            txt(emptyHint, 12, color: c.labSoft, lines: 2),
          if (kind == _RefKind.vibe && length > 0)
            toggle(
              l.styleLabNormalize,
              p.normalizeVibeStrength,
              (v) => edit(p.copyWith(normalizeVibeStrength: v)),
            ),
          for (var i = 0; i < length; i++)
            switch (kind) {
              _RefKind.source => source(),
              _RefKind.precise => precise(i),
              _RefKind.vibe => vibe(i),
            },
        ],
      ),
    );
    return add ? widget.drop?.call(content, image: insert) ?? content : content;
  }

  Widget refCard(
    Uint8List bytes,
    String title,
    bool enabled,
    ValueChanged<bool> toggleRef,
    VoidCallback remove,
    List<Widget> controls,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: surface(radius: 12, color: c.labLow, border: c.labLine),
      child: Column(
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.memory(
                  bytes,
                  width: 43,
                  height: 43,
                  fit: BoxFit.cover,
                  cacheWidth: 100,
                  errorBuilder: (_, e, s) => glyph(UiGlyphs.image),
                ),
              ),
              Expanded(child: txt(title, 12.5, color: c.labInk)),
              toggle(l.modelService_enable, enabled, toggleRef),
              button(
                on: remove,
                icon: UiGlyphs.trash,
                height: 28,
                tip: l.refs_remove,
              ),
            ],
          ),
          ...controls,
        ],
      ),
    );
  }

  Widget source() => refCard(
    p.sourceImage!,
    l.drop_img2img,
    sourceEnabled,
    (v) => refresh(() => sourceEnabled = v),
    () => edit(p.copyWith(sourceImage: null)),
    [
      slider(
        l.editor_intensity,
        p.strength,
        (v) => edit(p.copyWith(strength: v)),
      ),
      slider(l.blocks_paramNoise, p.noise, (v) => edit(p.copyWith(noise: v))),
    ],
  );
  Widget precise(int i) {
    final r = p.preciseReferences[i];
    void change(PreciseReference? value) {
      final list = p.preciseReferences.toList();
      if (value == null) {
        list.removeAt(i);
      } else {
        list[i] = value;
      }
      edit(p.copyWith(preciseReferences: list));
    }

    final max = spec.characterReferenceStrengthMax;
    return refCard(
      r.image,
      '#${i + 1}',
      r.enabled,
      (v) => change(r.copyWith(enabled: v)),
      () => change(null),
      [
        select(
          {
            PreciseRefType.character: l.roleCast,
            PreciseRefType.style: l.preciseRef_typeStyle,
            PreciseRefType.characterAndStyle: l.gen_preciseBoth,
            if (spec.outfitReferences || r.type == PreciseRefType.outfit)
              PreciseRefType.outfit: l.preciseRef_typeOutfit,
          },
          r.type,
          (v) => change(r.copyWith(type: v, preferSameOutfit: null)),
        ),
        if (!r.isSupportedBy(spec))
          txt(l.styleLabPaused, 12, color: c.labSoft, lines: 2),
        if (spec.outfitReferences && r.type.supportsPreferSameOutfit)
          toggle(
            l.styleLabOutfit,
            r.effectivePreferSameOutfit,
            (v) => change(r.copyWith(preferSameOutfit: v)),
          ),
        if (max > 0)
          slider(
            l.editor_intensity,
            r.strength.clamp(0.0, max),
            (v) => change(r.copyWith(strength: v)),
            max: max,
          ),
        if (spec.characterReferenceFidelity)
          slider(
            l.refs_fidelity,
            r.fidelity,
            (v) => change(r.copyWith(fidelity: v)),
          ),
      ],
    );
  }

  Widget vibe(int i) {
    final r = p.vibeReferencesV4[i];
    void change(VibeReference? value) {
      final list = p.vibeReferencesV4.toList();
      if (value == null) {
        list.removeAt(i);
      } else {
        list[i] = value;
      }
      edit(p.copyWith(vibeReferencesV4: list));
    }

    return refCard(
      r.rawImageData!,
      r.displayName,
      r.enabled,
      (v) => change(r.copyWith(enabled: v)),
      () => change(null),
      [
        slider(
          l.vibe_saveToLibrary_strength,
          r.strength,
          (v) => change(r.copyWith(strength: v)),
          min: .01,
        ),
        slider(
          l.vibe_saveToLibrary_infoExtracted,
          r.infoExtracted,
          (v) => change(
            r.copyWith(infoExtracted: v, vibeEncoding: '', encodingModel: null),
          ),
          min: .01,
        ),
      ],
    );
  }
}
