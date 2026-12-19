part of 'game_workshop_view.dart';

extension _NodeWorkshopShell on _GameWorkshopViewState {
  GameNodeSession _ensureNodeSession(GameProject p) {
    final existing = _nodeSession;
    if (existing != null && identical(existing.project, p)) {
      return existing;
    }
    final created = GameNodeSession(p);
    _nodeSession = created;
    return created;
  }

  void _openNodePage(NodeWorkshopPage page, {String? focusNodeId}) {
    if (!_saveFile()) return;
    _refresh(() {
      nodePage = page;
      nodeFocusId = focusNodeId;
      drawerOpen = false;
      confirm = false;
    });
  }

  void _mutateNodeProject() {
    _edit(() {});
  }

  void _upgradeLegacyToNodeEngine(GameProject p) {
    _edit(() {
      GameNodeSamples.upgradeLegacyProject(p);
      _nodeSession = GameNodeSession(p);
      nodePage = NodeWorkshopPage.create;
    });
    _flush();
  }

  Widget _nodeRailPanes(GameProject p) {
    final c = context.ui;
    final ne = p.nodeEngine!;
    final jobs =
        widget.art?.read().where((b) => b.project == p.id).length ?? 0;

    Widget sectionLabel(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 5),
      child: Text(
        title,
        style: UiText.sans(
          11,
          color: c.faint,
          weight: FontWeight.w600,
        ),
      ),
    );

    Widget railItem(NodeWorkshopPage page, {int? count}) {
      final selected = nodePage == page;
      return UiPressable(
        key: ValueKey('node-rail-${page.id}'),
        onTap: () => _openNodePage(page),
        builder: (_, hover) => Container(
          height: 33,
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected
                ? NodeWorkshopPalette.shellGoldBg(c)
                : hover
                ? c.hover
                : null,
            borderRadius: BorderRadius.circular(7),
            border: selected
                ? Border.all(
                    color: NodeWorkshopPalette.shellGoldBorder(c),
                  )
                : null,
          ),
          child: Row(
            spacing: 9,
            children: [
              UiGlyph(
                page.glyph,
                size: 14.5,
                color: selected ? c.goldInk : c.muted,
              ),
              Expanded(
                child: Text(
                  page.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    13,
                    color: selected ? c.ink : c.ink.withValues(alpha: 0.88),
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (count != null)
                Text(
                  '$count',
                  style: UiText.mono(
                    11,
                    color: selected ? c.goldInk : c.faint,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (blind) {
      return ListView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          railItem(NodeWorkshopPage.overview),
          Padding(
            padding: const EdgeInsets.all(10),
            child: UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () => _refresh(() => revealed = true),
              children: [
                const UiGlyph(UiGlyphs.eye, size: 13),
                Text(context.l10n.gwReveal),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      key: PageStorageKey('node-rail-${p.id}'),
      primary: false,
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        sectionLabel('制作'),
        railItem(NodeWorkshopPage.create),
        railItem(NodeWorkshopPage.graph, count: ne.graph.nodes.length),
        railItem(NodeWorkshopPage.stage),
        railItem(NodeWorkshopPage.state),
        railItem(NodeWorkshopPage.subgraphs, count: ne.subgraphs.length),
        sectionLabel('项目资产'),
        railItem(NodeWorkshopPage.assetChars, count: ne.assets.chars.length),
        railItem(NodeWorkshopPage.assetScenes, count: ne.assets.scenes.length),
        railItem(
          NodeWorkshopPage.assetScripts,
          count: ne.assets.scriptLines.length,
        ),
        railItem(NodeWorkshopPage.assetTables, count: ne.assets.tables.length),
        railItem(
          NodeWorkshopPage.assetMedia,
          count: ne.assets.audioTracks.length + ne.assets.cgGallery.length,
        ),
        railItem(
          NodeWorkshopPage.assetWorld,
          count: p.world?.entries.length ?? 0,
        ),
        sectionLabel('制作管理'),
        if (widget.art != null)
          railItem(NodeWorkshopPage.art, count: jobs > 0 ? jobs : null),
        railItem(NodeWorkshopPage.worldline, count: ne.worldlines.length),
        railItem(NodeWorkshopPage.overview),
      ],
    );
  }

  Widget _nodeFooter(GameProject p) {
    final c = context.ui;
    final report = GameNodeDiagnostics.analyze(p);
    Widget footBtn(
      NodeWorkshopPage page,
      String label,
      String glyph, {
      bool hasError = false,
    }) {
      final active = nodePage == page;
      return Expanded(
        child: Container(
          height: 28,
          decoration: BoxDecoration(
            border: Border.all(
              color: active ? NodeWorkshopPalette.shellGoldBorder(c) : c.line,
            ),
            borderRadius: BorderRadius.circular(7),
            color: active ? NodeWorkshopPalette.shellGoldBg(c) : c.panel,
          ),
          child: UiBtn(
            key: ValueKey('node-footer-${page.id}'),
            tone: UiBtnTone.ghost,
            size: UiBtnSize.small,
            tooltip: label,
            onTap: () => _openNodePage(page),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            children: [
              UiGlyph(
                glyph,
                size: 13,
                color: hasError
                    ? c.error
                    : active
                    ? c.goldInk
                    : c.muted,
              ),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      key: const Key('node-workshop-footer'),
      height: 47,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        spacing: 6,
        children: [
          footBtn(
            NodeWorkshopPage.diagnostics,
            '检查与诊断',
            UiGlyphs.check,
            hasError: !report.canPublish,
          ),
          footBtn(
            NodeWorkshopPage.collab,
            '协作与防剧透',
            UiGlyphs.wrench,
          ),
        ],
      ),
    );
  }

  Widget _nodeEditor(GameProject p) {
    final c = context.ui;
    final session = _ensureNodeSession(p);

    if (blind && nodePage != NodeWorkshopPage.collab) {
      return NodeProjectOverviewView(
        project: p,
        onMutate: _mutateNodeProject,
        onPlay: () => _openNodePage(NodeWorkshopPage.play),
        onPublish: () => _launch(true),
        onExport: () => widget.exportFile(p),
      );
    }

    final Widget body = switch (nodePage) {
      NodeWorkshopPage.create => NodeCreativeDeskView(
        session: session,
        artwork: widget.artwork,
        onMutate: _mutateNodeProject,
        onNavigate: (pg) => _openNodePage(pg),
        onOpenPlay: () => _openNodePage(NodeWorkshopPage.play),
      ),
      NodeWorkshopPage.graph => NodeGraphCanvasView(
        session: session,
        artwork: widget.artwork,
        focusNodeId: nodeFocusId,
        onMutate: _mutateNodeProject,
        onNavigate: (pg) => _openNodePage(pg),
      ),
      NodeWorkshopPage.stage => NodeStageLabView(
        project: p,
        artwork: widget.artwork,
        onMutate: _mutateNodeProject,
      ),
      NodeWorkshopPage.state => NodeStateSaveView(
        session: session,
        onMutate: _mutateNodeProject,
      ),
      NodeWorkshopPage.subgraphs => NodeSubgraphsLibraryView(
        project: p,
        onMutate: _mutateNodeProject,
        onInstallAndOpenGraph: () => _openNodePage(NodeWorkshopPage.graph),
      ),
      NodeWorkshopPage.assetChars => NodeCharsAssetView(
        project: p,
        artwork: widget.artwork,
        attach: widget.attach,
        onMutate: _mutateNodeProject,
        onOpenStage: () => _openNodePage(NodeWorkshopPage.stage),
      ),
      NodeWorkshopPage.assetScenes => NodeScenesAssetView(
        project: p,
        artwork: widget.artwork,
        attach: widget.attach,
        onMutate: _mutateNodeProject,
        onOpenStage: () => _openNodePage(NodeWorkshopPage.stage),
      ),
      NodeWorkshopPage.assetScripts => NodeScriptsAssetView(
        session: session,
        onMutate: _mutateNodeProject,
        onPlayFromBeat: (lineId) {
          session.galStartAt(lineId);
          _openNodePage(NodeWorkshopPage.play);
        },
      ),
      NodeWorkshopPage.assetTables => NodeTablesAssetView(
        session: session,
        onMutate: _mutateNodeProject,
      ),
      NodeWorkshopPage.assetMedia => NodeMediaAssetView(
        project: p,
        artwork: widget.artwork,
        onMutate: _mutateNodeProject,
      ),
      NodeWorkshopPage.assetWorld => NodeWorldAssetView(
        project: p,
        shelf: widget.shelf,
        artwork: widget.artwork,
        attach: widget.attach,
        onEdit: _edit,
      ),
      NodeWorkshopPage.art => widget.art != null
          ? ArtWorkspace(
              key: ValueKey('node-art-${p.id}'),
              desk: widget.art!,
              project: p.id,
              source: p,
              focus: artFocus,
              onSelect: (id) => artFocus = id,
              openAudio: widget.sounds == null
                  ? null
                  : (s) => editSceneSounds(context, s, widget.sounds!, _edit),
            )
          : Center(
              child: Text(
                '当前环境未连接美术托单服务',
                style: UiText.sans(13, color: c.muted),
              ),
            ),
      NodeWorkshopPage.worldline => NodeWorldlinesView(
        session: session,
        orbit: widget.orbit,
        onMutate: _mutateNodeProject,
        onReturnToDesk: () => _openNodePage(NodeWorkshopPage.create),
      ),
      NodeWorkshopPage.overview => NodeProjectOverviewView(
        project: p,
        onMutate: _mutateNodeProject,
        onPlay: () => _openNodePage(NodeWorkshopPage.play),
        onPublish: () => _launch(true),
        onExport: () => widget.exportFile(p),
      ),
      NodeWorkshopPage.diagnostics => NodeDiagnosticsView(
        project: p,
        onJumpToNode: (id) =>
            _openNodePage(NodeWorkshopPage.graph, focusNodeId: id),
      ),
      NodeWorkshopPage.collab => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: _settingsPage(p),
          ),
        ),
      ),
      NodeWorkshopPage.play => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 10,
              children: [
                UiBtn(
                  key: const Key('node-play-exit'),
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => _openNodePage(NodeWorkshopPage.create),
                  children: const [
                    UiGlyph(UiGlyphs.arrowLeft, size: 13),
                    Text('返回创作台'),
                  ],
                ),
                Text(
                  '${p.title} · 全屏实机试玩',
                  style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
                ),
                const Spacer(),
                UiBtn(
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => _openNodePage(NodeWorkshopPage.worldline),
                  children: const [
                    UiGlyph(UiGlyphs.evo, size: 13),
                    Text('分支世界线'),
                  ],
                ),
              ],
            ),
            Expanded(
              child: NodeLiveRuntimeSurface(
                session: session,
                artwork: widget.artwork,
                onChanged: () {
                  _refresh(() {});
                  _mutateNodeProject();
                },
                onOpenWorldline: () =>
                    _openNodePage(NodeWorkshopPage.worldline),
              ),
            ),
          ],
        ),
      ),
    };
    if (!conflict && feedback.isEmpty) return body;
    final l = context.l10n;
    final isErr = conflict || feedback == l.gwProblem;
    return Stack(
      children: [
        Positioned.fill(child: body),
        Positioned(
          top: 12,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: c.card.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: isErr ? c.error : c.goldInk),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: c.dark ? 0.36 : 0.12),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  UiGlyph(
                    isErr ? UiGlyphs.alert : UiGlyphs.check,
                    size: 13,
                    color: isErr ? c.error : c.goldInk,
                  ),
                  Text(
                    conflict ? l.gwConflict : feedback,
                    style: UiText.sans(
                      12,
                      color: isErr ? c.error : c.ink,
                      weight: FontWeight.w500,
                    ),
                  ),
                  UiIconBox(
                    glyph: UiGlyphs.close,
                    glyphSize: 12,
                    tooltip: l.common_close,
                    onTap: () => _refresh(() => feedback = ''),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
