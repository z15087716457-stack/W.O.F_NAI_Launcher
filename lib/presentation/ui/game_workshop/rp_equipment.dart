part of 'rp_workshop.dart';

extension _RpEquipment on _RpWorkshopState {
  Future<List<String>?> ask(
    String title,
    List<(String, String, int)> fields, {
    String? Function(List<String>)? validate,
    String? submit,
  }) {
    final values = fields.map((f) => f.$2).toList();
    String? issue;
    return showStudioDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => StudioDialogFrame(
          title: title,
          body: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 9,
              children: [
                for (final (i, f) in fields.indexed) ...[
                  label(f.$1),
                  _EditorText(
                    key: ValueKey(i),
                    id: 'dialog-$i',
                    value: values[i],
                    lines: f.$3,
                    change: (text) => values[i] = text,
                  ),
                ],
                if (issue != null)
                  Text(issue!, style: UiText.sans(12, color: c.error)),
              ],
            ),
          ),
          actions: [
            btn(l.common_cancel, () => Navigator.pop(ctx), ghost: true),
            btn(
              submit ?? l.common_save,
              () {
                final problem = values.first.trim().isEmpty
                    ? fields.first.$1
                    : validate?.call(values);
                if (problem != null) {
                  update(() => issue = problem);
                  return;
                }
                Navigator.pop(ctx, values);
              },
              primary: true,
              key: 'dialog-save',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> editLore(int? i) async {
    final old = i == null ? null : doc.lore[i];
    final input = await ask(l.gwWorldBooks, [
      (l.rpStageLabel, old?.name ?? '', 1),
      (l.stageRpKeys, old?.keys.join(', ') ?? '', 1),
      (l.stageRpWorld, old?.content ?? '', 4),
    ]);
    if (input == null || !mounted) return;
    final tags = input[1]
        .split(RegExp('[,，]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final item =
        (old ??
                TextLorebookEntry(
                  id: rpId(),
                  name: '',
                  keys: const [],
                  content: '',
                ))
            .copyWith(
              name: input.first,
              keys: tags,
              content: input.last,
              triggerMode: tags.isEmpty
                  ? LorebookTriggerMode.constant
                  : LorebookTriggerMode.keyword,
            );
    change(() {
      if (i == null) {
        doc.lore.add(item);
      } else {
        doc.lore[i] = item;
      }
    });
  }

  Future<void> editCard([int? i, bool scene = false]) async {
    final previous = i == null ? null : doc.panels[i];
    TextStoryBoardCard? result;
    if (scene || previous?.isScene == true) {
      final values = await ask(
        l.stageRpSceneCard,
        [
          (l.rpStageLabel, previous?.title ?? '', 1),
          (l.gwShelfDescription, previous?.summary ?? '', 2),
          (l.stageRpSceneState, jsonEncode(previous?.sceneState ?? {}), 2),
          ('HTML', previous?.html ?? '', 7),
        ],
        validate: (v) {
          final check = SceneHtmlSanitizer.validateSceneHtml(v.last);
          if (!check.ok) return check.errors.join('\n');
          try {
            if (jsonDecode(v[2]) is! Map) return l.stageRpSceneState;
          } on FormatException {
            return l.stageRpSceneState;
          }
          return null;
        },
      );
      if (values == null) return;
      result = TextStoryBoardCard(
        id: previous?.id ?? rpId(),
        title: values.first,
        kind: TextStoryBoardCardKind.scene,
        summary: values[1],
        sceneState: jsonDecode(values[2]) as Map<String, dynamic>,
        stateSchema: previous?.stateSchema ?? const {},
        actionsEmitted: previous?.actionsEmitted ?? const [],
        icon: previous?.icon ?? '',
        tone: previous?.tone ?? '',
        titleBorder: previous?.titleBorder ?? false,
        titleFill: previous?.titleFill ?? false,
        html: SceneHtmlSanitizer.validateSceneHtml(values.last).sanitizedHtml,
        collapsed: previous?.collapsed ?? false,
        pinToContext: previous?.pinToContext ?? true,
        updatedAt: DateTime.now(),
      );
    } else {
      result = await editRpCard(context, previous);
    }
    if (result == null || !mounted) return;
    final card = result.copyWith(
      clearForgeSessionFile: true,
      previousHtml: '',
      rpFields: previous == null
          ? result.editableRpFields
          : previous.rpFields.where(result.editableRpFields.contains).toList(),
    );
    change(() {
      if (i == null) {
        doc.panels.add(card);
      } else {
        doc.panels[i] = card;
      }
    });
  }

  Future<void> item(int tab, [int? position]) async {
    final old = doc.deck.tabs[tab];
    final it = position == null ? null : old.items[position];
    final fields = await ask(l.stageRpAction, [
      (l.rpStageLabel, it?.name ?? '', 1),
      (l.stageRpEquipment, it?.verb ?? '', 1),
      (l.gwShelfDescription, it?.hint ?? '', 2),
      (l.roleLook, it?.meta ?? '', 1),
    ]);
    if (fields == null || !mounted) return;
    final next = (it ?? TextActionItem(id: rpId(), name: '')).copyWith(
      name: fields.first,
      verb: fields[1],
      hint: fields[2],
      meta: fields[3],
    );
    final items = [...old.items];
    if (position == null) {
      items.add(next);
    } else {
      items[position] = next;
    }
    setTab(tab, old.copyWith(items: items));
  }

  void setTab(int i, TextActionTab next) => change(() {
    doc.deck = doc.deck.copyWith(tabs: [...doc.deck.tabs]..[i] = next);
  });

  List<Widget> equipment() => [
    label(l.stageRpCardHelp),
    const SizedBox(height: 14),
    section(l.textStudio_tabBoard, [
      btn(
        l.textStudio_boardAddCard,
        editCard,
        key: 'add-card',
        glyph: UiGlyphs.plus,
      ),
      btn(
        l.stageRpSceneCard,
        () => editCard(null, true),
        glyph: UiGlyphs.layers,
        key: 'scene-card',
      ),
      bank('panel', l.stageRpImport),
      for (final (i, card) in doc.panels.indexed) ...[
        rpCardTile(
          card: card,
          edit: () => editCard(i),
          remove: () => change(() => doc.panels.removeAt(i)),
          pin: () => change(
            () =>
                doc.panels[i] = card.copyWith(pinToContext: !card.pinToContext),
          ),
          collapse: () => change(
            () => doc.panels[i] = card.copyWith(collapsed: !card.collapsed),
          ),
          check: (n) => change(() {
            final checks = List.generate(
              card.items.length,
              (j) => j < card.checked.length && card.checked[j],
            );
            checks[n] = !checks[n];
            doc.panels[i] = card.copyWith(checked: checks);
          }),
        ),
        Row(
          children: [
            Expanded(
              child: label(
                card.pinToContext && card.editableRpFields.isNotEmpty
                    ? l.stageRpAllow
                    : card.title,
              ),
            ),
            icon(
              UiGlyphs.arrowUp,
              l.layer_moveUp,
              i > 0
                  ? () => change(
                      () => doc.panels.insert(i - 1, doc.panels.removeAt(i)),
                    )
                  : null,
            ),
            icon(
              UiGlyphs.arrowDown,
              l.layer_moveDown,
              i + 1 < doc.panels.length
                  ? () => change(
                      () => doc.panels.insert(i + 1, doc.panels.removeAt(i)),
                    )
                  : null,
            ),
          ],
        ),
        if (card.pinToContext)
          for (final k in card.editableRpFields)
            toggle(
              k,
              card.rpFields.contains(k),
              () => change(() {
                final keys = {...card.rpFields};
                if (!keys.remove(k)) keys.add(k);
                doc.panels[i] = card.copyWith(rpFields: keys.toList());
              }),
            ),
      ],
    ]),
    section(l.stageRpAction, [
      for (final (i, tab) in doc.deck.tabs.indexed) ...[
        Row(
          children: [
            Expanded(
              child: field(
                'tab-${tab.id}',
                '',
                tab.title,
                (v) => doc.deck = doc.deck.copyWith(
                  tabs: [...doc.deck.tabs]..[i] = tab.copyWith(title: v),
                ),
              ),
            ),
            icon(
              UiGlyphs.trash,
              l.refs_remove,
              () => change(
                () => doc.deck = doc.deck.copyWith(
                  tabs: [...doc.deck.tabs]..removeAt(i),
                ),
              ),
            ),
          ],
        ),
        for (final (n, entry) in tab.items.indexed)
          Row(
            children: [
              Expanded(
                child: btn(
                  entry.name,
                  () => item(i, n),
                  glyph: UiGlyphs.pencil,
                  ghost: true,
                ),
              ),
              icon(
                UiGlyphs.trash,
                l.refs_remove,
                () =>
                    setTab(i, tab.copyWith(items: [...tab.items]..removeAt(n))),
              ),
            ],
          ),
        btn(
          l.gwMarkBox,
          () => item(i),
          glyph: UiGlyphs.plus,
          key: 'add-item-$i',
        ),
      ],
      btn(
        l.stageRpDeck,
        () => change(() {
          doc.deck = doc.deck.copyWith(
            tabs: [
              ...doc.deck.tabs,
              TextActionTab(
                id: rpId(),
                title: '${l.gwMarkBox} ${doc.deck.tabs.length + 1}',
              ),
            ],
          );
        }),
        glyph: UiGlyphs.plus,
        key: 'add-tab',
      ),
    ]),
  ];
}
