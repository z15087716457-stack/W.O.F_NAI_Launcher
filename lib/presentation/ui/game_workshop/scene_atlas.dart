part of 'scene_player.dart';

/// The atlas has an inspection cursor of its own. Only the continue button
/// hands that position to the player, and only a later action appends a visit.
extension _SceneAtlas on _ScenePlayerState {
  void _inspectAt(int id) {
    FocusScope.of(context).unfocus();
    _update(() {
      _saveMemo();
      _inspect = id;
      _find = '';
      _marked = _album = false;
    });
  }

  void _continueAt() {
    final id = _point;
    if (surveying) {
      surveying = false;
      widget.onEnter?.call(run);
    }
    _toggle();
    if (cursor != id) {
      expandedPanel = null;
      surfaceRevision++;
    }
    cursor = id;
    if (widget.trial case final trial?) {
      trial.seek(id);
      run = trial.run;
      widget.trials!.save(trial);
    }
  }

  Widget _history() {
    final l = context.l10n, c = context.ui;
    final visits = {for (final v in run.visits) v.id: v};
    final scenes = {
      for (final v in run.visits) v.id: run.project.scene(v.scene)!,
    };
    final positions = {for (final (i, v) in run.visits.indexed) v.id: i + 1};
    final rows = <VisitRow<int>>[
      for (final v in run.visits)
        (
          id: v.id,
          parent: v.parent,
          title:
              (v.scene.isEmpty || visits[v.parent]?.scene == v.scene) &&
                  v.action.isNotEmpty
              ? v.action
              : scenes[v.id]!.name,
          action: v.action,
          note: v.note,
        ),
    ];
    final index = VisitRoutes(rows);
    final selected = visits[_point]!;
    final shots = index
        .path(_point)
        .where((id) => scenes[id]!.illustrated)
        .toList();

    String stamp(int id) => run.project.usesTime
        ? gameClock(visits[id]!.frame.minute)
        : '#${positions[id]!.toString().padLeft(2, '0')}';
    Widget? picture(int id, {required bool thumbnail}) {
      final scene = scenes[id]!;
      if (!scene.illustrated) return null;
      if (thumbnail) {
        return Image(
          image: ResizeImage.resizeIfNeeded(
            144,
            null,
            widget.artwork(scene.art ?? scene.portrait ?? scene.expression!),
          ),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => UiGlyph(UiGlyphs.image, color: c.muted),
        );
      }
      return StagePicture(
        image: widget.artwork,
        backdrop: scene.art,
        portrait: scene.portrait,
        expression: scene.expression,
        cover: true,
      );
    }

    final searching = _marked || _find.trim().isNotEmpty;
    Widget map() {
      if (_album) return _albumView(shots, scenes, visits);
      final needle = _find.trim().toLowerCase();
      final tree = VisitTree<int>(
        key: ValueKey((_marked, _find)),
        rows: searching
            ? [
                for (final row in rows)
                  if ((!_marked || row.note.isNotEmpty) &&
                      [
                        row.note,
                        row.title,
                        row.action,
                        scenes[row.id]!.body,
                        visits[row.id]!.route,
                      ].any((v) => v.toLowerCase().contains(needle)))
                    (
                      id: row.id,
                      parent: null,
                      title: row.title,
                      action: visits[row.id]!.route.isEmpty
                          ? row.action
                          : visits[row.id]!.route,
                      note: row.note,
                    ),
              ]
            : rows,
        head: run.head,
        current: _point,
        select: _inspectAt,
      );
      if (tree.rows.isEmpty) {
        return Center(
          child: Text(l.rpLineNoMatch, style: UiText.sans(13, color: c.muted)),
        );
      }
      if (searching) return tree;
      return OrbitMap<int>(
        tree: tree,
        actions: widget.orbit,
        heading: run.project.title,
        image: picture,
        stamp: stamp,
      );
    }

    final markButton = UiIconBox(
      glyph: UiGlyphs.pin,
      tooltip: _marked ? l.rpLineAll : l.rpLineMarked,
      tone: _marked ? UiIconBoxTone.on : UiIconBoxTone.plain,
      onTap: () => _update(() {
        _marked = !_marked;
        _album = false;
      }),
    );

    Widget header() => WindowHeader(
      enabled: !widget.besideDesigner,
      minimumInlineWidth: 720,
      inlineDragWidth: 18,
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 660, tight = box.maxWidth < 440;
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 9 : 19,
              vertical: 9,
            ),
            child: Row(
              spacing: compact ? 5 : 11,
              children: [
                UiIconBox(
                  glyph: UiGlyphs.arrowLeft,
                  tooltip: l.wlBack,
                  onTap: _toggle,
                ),
                if (!tight)
                  Text(
                    l.gwWorlds,
                    style: UiText.sans(
                      14,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                  ),
                if (!compact) const Spacer(),
                if (shots.isNotEmpty || _album)
                  if (compact)
                    UiIconBox(
                      glyph: _album ? UiGlyphs.branch : UiGlyphs.image,
                      tooltip: _album ? l.gwMap : l.gwTrail,
                      onTap: () => _update(() => _album = !_album),
                    )
                  else
                    UiSegmented<bool>(
                      values: const [false, true],
                      selected: _album,
                      labelOf: (album) => album ? l.rpLineAlbum : l.gwMap,
                      onChanged: (value) => _update(() => _album = value),
                    ),
                if (!compact) const Spacer(),
                if (!_album) ...[
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 228),
                      child: UiSearchField(
                        key: const Key('visit-search'),
                        value: _find,
                        hint: l.rpLineSearch,
                        height: 31,
                        onChanged: (v) => _update(() => _find = v),
                      ),
                    ),
                  ),
                  if (!preview) markButton,
                ] else ...[
                  if (compact) const Spacer(),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: () => _update(() => _labels = !_labels),
                    children: [Text(_labels ? l.gwHideLabels : l.gwShowLabels)],
                  ),
                ],
                UiIconBox(
                  glyph: UiGlyphs.clock,
                  tooltip: l.gwHistoryAt,
                  onTap: () => _inspectAt(run.head),
                ),
              ],
            ),
          );
        },
      ),
    );

    Widget detail(int id, bool pinned, bool narrow) {
      final record = visits[id]!, page = scenes[id]!;
      final arm = index.start[id]!;
      final stem = visits[arm]!;
      final route = index.title(arm, l.gwMainRoute);
      final text = record.frame.custom?['summary'];
      final prose = text is String ? text : page.body;
      final art = picture(id, thumbnail: false);
      final prior = record.parent;
      final next = index.children[id];
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 17, 20, 14),
        key: ValueKey((id, pinned)),
        children: [
          Row(
            spacing: 8,
            children: [
              Text(stamp(id), style: UiText.mono(12, color: c.goldInk)),
              if (id == run.head)
                Expanded(
                  child: Text(
                    l.rpLineCurrent,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(11, color: c.ok),
                  ),
                )
              else
                const Spacer(),
              UiIconBox(
                glyph: UiGlyphs.chevronLeft,
                tooltip: l.gwRoutePrev,
                onTap: prior == null
                    ? null
                    : () => pinned
                          ? _update(() => _pinned = prior)
                          : _inspectAt(prior),
              ),
              UiIconBox(
                glyph: UiGlyphs.chevronRight,
                tooltip: l.gwRouteNext,
                onTap: next == null
                    ? null
                    : () {
                        final child = next.firstWhere(
                          index.path(run.head).contains,
                          orElse: () => next.first,
                        );
                        if (pinned) {
                          _update(() => _pinned = child);
                        } else {
                          _inspectAt(child);
                        }
                      },
              ),
            ],
          ),
          if (art != null && !narrow) ...[
            const SizedBox(height: 12),
            UiPressable(
              onTap: () => openSceneIllustration(context, page, widget.artwork),
              builder: (_, hover) => ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(aspectRatio: 1.8, child: art),
              ),
            ),
          ],
          SizedBox(height: narrow ? 6 : 17),
          Row(
            spacing: 14,
            children: [
              if (art != null && narrow)
                UiPressable(
                  onTap: () =>
                      openSceneIllustration(context, page, widget.artwork),
                  builder: (_, hover) => ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 80, height: 50, child: art),
                  ),
                ),
              Expanded(
                child: Text(
                  page.name,
                  style: literaryType(narrow ? 19 : 23, c.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (prose.isNotEmpty)
            SelectionArea(
              child: Text(
                prose,
                style: UiText.sans(14, color: c.ink).copyWith(height: 1.85),
              ),
            ),
          if (record.action.isNotEmpty &&
              (preview ||
                  record.action != (stem.route.isEmpty ? route : stem.route)))
            Container(
              margin: const EdgeInsets.only(top: 15),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.card,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                spacing: 9,
                children: [
                  UiGlyph(UiGlyphs.branch, size: 15, color: c.goldInk),
                  Expanded(
                    child: Text(
                      record.action,
                      style: UiText.sans(13, color: c.ink),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 18),
          for (final stat in run.project.stats.where((s) => !s.hidden))
            if (record.frame.values[stat.id] case final value?)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        stat.name,
                        style: UiText.sans(13, color: c.muted),
                      ),
                    ),
                    Text(
                      stat.show(value),
                      style: UiText.mono(13, color: c.ink),
                    ),
                  ],
                ),
              ),
          if (!preview)
            RouteCaption(
              key: ValueKey(arm),
              title: route,
              saved: stem.route,
              onFork: pinned || stem.parent == null
                  ? null
                  : () => _inspectAt(stem.parent!),
              onRename: pinned
                  ? null
                  : (name) => _update(() {
                      _saveMemo();
                      run = widget.annotate!(run.id, arm, name, route: true);
                    }),
            ),
          if (!pinned && !preview) ...[
            const SizedBox(height: 10),
            Row(
              spacing: 8,
              children: [
                UiIconBox(
                  glyph: UiGlyphs.pin,
                  tooltip: selected.note.isEmpty
                      ? l.gwRouteSave
                      : l.gwClearMark,
                  color: selected.note.isEmpty ? c.faint : c.goldInk,
                  onTap: () => _update(() {
                    _memo = selected.note.isEmpty
                        ? '${page.name} · ${stamp(id)}'
                        : '';
                    _saveMemo();
                  }),
                ),
                Expanded(
                  child: UiTextInput(
                    key: ValueKey((id, selected.note)),
                    hint: l.gwMemo,
                    value: selected.note,
                    submitOnBlur: false,
                    onChanged: (text) => _memo = text,
                    onSubmitted: (_) => _update(_saveMemo),
                  ),
                ),
              ],
            ),
          ],
          if (pinned && record.note.isNotEmpty)
            Text(record.note, style: UiText.sans(13, color: c.goldInk)),
        ],
      );
    }

    final actions = Padding(
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 16),
      child: Row(
        spacing: 8,
        children: [
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () =>
                _update(() => _pinned = _pinned == null ? _point : null),
            children: [
              const UiGlyph(UiGlyphs.layers),
              Text(_pinned == null ? l.rpLineCompare : l.rpLineCompareEnd),
            ],
          ),
          Expanded(
            child: UiBtn(
              key: const Key('visit-continue'),
              expand: true,
              tone: UiBtnTone.solid,
              onTap: _continueAt,
              size: UiBtnSize.large,
              children: [
                const UiGlyph(UiGlyphs.arrowRight),
                Text(
                  _point == cursor
                      ? (surveying ? l.wlContinue : l.wlBack)
                      : l.rpLineContinue,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return ColoredBox(
      color: c.page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header(),
          SizedBox(height: 1, child: ColoredBox(color: c.line)),
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, box) {
                final narrow = box.maxWidth < 740;
                final details = Column(
                  children: [
                    Expanded(
                      child: Flex(
                        direction: narrow && box.maxWidth < 460
                            ? Axis.vertical
                            : Axis.horizontal,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_pinned case final id?) ...[
                            Expanded(child: detail(id, true, narrow)),
                            Container(height: 1, width: 1, color: c.line),
                          ],
                          Expanded(child: detail(_point, false, narrow)),
                        ],
                      ),
                    ),
                    actions,
                  ],
                );
                final panel = DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.panel,
                    border: narrow
                        ? Border(top: BorderSide(color: c.line))
                        : Border(left: BorderSide(color: c.line)),
                  ),
                  child: details,
                );
                if (narrow) {
                  return Column(
                    children: [
                      Expanded(flex: _pinned == null ? 5 : 3, child: map()),
                      Expanded(flex: _pinned == null ? 6 : 8, child: panel),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: map()),
                    SizedBox(
                      width: _pinned == null
                          ? math.min(382, box.maxWidth * .404)
                          : math.min(740, box.maxWidth * .68),
                      child: panel,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _albumView(
    List<int> shots,
    Map<int, GameScene> pages,
    Map<int, GameVisit> visits,
  ) {
    final c = context.ui;
    if (shots.isEmpty) {
      return Center(
        child: Text(
          context.l10n.rpLineEmptyAlbum,
          style: UiText.sans(13, color: c.muted),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      separatorBuilder: (_, _) => const SizedBox(height: 34),
      itemCount: shots.length,
      itemBuilder: (context, i) {
        final id = shots[i], page = pages[id]!, visit = visits[id]!;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: UiPressable(
              onTap: () => _inspectAt(id),
              builder: (_, hover) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AspectRatio(
                      aspectRatio: 1.82,
                      child: StagePicture(
                        image: widget.artwork,
                        backdrop: page.art,
                        portrait: page.portrait,
                        expression: page.expression,
                      ),
                    ),
                  ),
                  if (_labels) ...[
                    const SizedBox(height: 15),
                    Text(
                      page.name,
                      style: literaryType(21, hover ? c.goldInk : c.ink),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      visit.note.isNotEmpty ? visit.note : page.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        14,
                        color: c.muted,
                      ).copyWith(height: 1.8),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
