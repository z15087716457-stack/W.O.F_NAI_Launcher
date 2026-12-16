import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../text_studio/opening_controls.dart';
import '../text_studio/text_studio_widgets.dart' show TextStudioInputField;

Future<bool> _confirmDiscard(BuildContext context) {
  final l = context.l10n;
  return confirmStudioAction(
    context,
    title: l.styleExplore_discardChangesTitle,
    message: l.styleExplore_discardChangesMessage,
    confirmLabel: l.modelSettings_discard,
    glyph: UiGlyphs.pencil,
  );
}

class WorkshopOpeningEditor extends StatefulWidget {
  const WorkshopOpeningEditor({
    super.key,
    required this.templates,
    required this.initialId,
    required this.stories,
    required this.save,
    required this.play,
    required this.remove,
    required this.restore,
    required this.close,
  });
  final List<TextScenarioTemplate> templates;
  final String initialId;
  final List<TextStory> stories;
  final TextScenarioTemplate Function(TextScenarioTemplate) save;
  final void Function(TextScenarioTemplate, TextStoryEngine) play;
  final ValueChanged<String> remove;
  final VoidCallback restore, close;

  @override
  State<WorkshopOpeningEditor> createState() => _WorkshopOpeningEditorState();
}

class _WorkshopOpeningEditorState extends State<WorkshopOpeningEditor> {
  late String selected = widget.initialId;
  var _form = GlobalKey<_OpeningFormState>();

  void _select(String id) {
    if (selected == id) return;
    setState(() {
      selected = id;
      _form = GlobalKey<_OpeningFormState>();
    });
  }

  Future<void> _leave([String? id]) async {
    if (id == selected) return;
    if (_form.currentState?.dirty == true) {
      if (!await _confirmDiscard(context) || !mounted) return;
    }
    if (id == null) {
      widget.close();
    } else {
      _select(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    final current = widget.templates.where((t) => t.id == selected).firstOrNull;
    return ColoredBox(
      color: c.page,
      child: Column(
        children: [
          WindowHeader(
            minimumInlineWidth: 340,
            dragBackground: true,
            dragBelowCaptions: true,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 8,
                children: [
                  UiIconBox(
                    key: const Key('opening-back'),
                    glyph: UiGlyphs.arrowLeft,
                    tooltip: l.wlBack,
                    onTap: _leave,
                  ),
                  Text(l.gwWorkshop, style: UiText.sans(12, color: c.muted)),
                  UiGlyph(UiGlyphs.chevronRight, color: c.faint, size: 12),
                  Flexible(
                    child: Text(
                      l.rpOpenings,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        13,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey(selected),
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 52),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Flexible(
                            child: UiAnchoredMenu(
                              items: [
                                for (final t in widget.templates)
                                  UiMenuItem(
                                    label: t.title,
                                    leading: OpeningIcon(template: t),
                                    checked: t.id == selected,
                                    onTap: () => _leave(t.id),
                                  ),
                                UiMenuItem(
                                  label: l.rpNewOpening,
                                  glyph: UiGlyphs.plus,
                                  divider: widget.templates.isNotEmpty,
                                  onTap: () => _leave(''),
                                ),
                                UiMenuItem(
                                  label: l.textStudio_restoreDefaultScenarios,
                                  glyph: UiGlyphs.refresh,
                                  onTap: widget.restore,
                                ),
                              ],
                              trigger: (open) => UiBtn(
                                key: const Key('opening-switch'),
                                onTap: open,
                                tone: UiBtnTone.ghost,
                                children: [
                                  Flexible(
                                    child: Text(
                                      current?.title ?? l.rpNewOpening,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.sans(
                                        19,
                                        color: c.ink,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const UiGlyph(UiGlyphs.chevronDown),
                                ],
                              ),
                            ),
                          ),
                          if (current != null)
                            UiIconBox(
                              glyph: UiGlyphs.trash,
                              tooltip: l.common_delete,
                              onTap: () async {
                                if (await confirmStudioRemoval(
                                      context,
                                      current.title,
                                    ) &&
                                    mounted) {
                                  widget.remove(current.id);
                                  _select('');
                                }
                              },
                            ),
                        ],
                      ),
                      _OpeningForm(
                        key: _form,
                        template: current,
                        stories: widget.stories,
                        save: (draft) {
                          final saved = widget.save(draft);
                          _select(saved.id);
                        },
                        play: widget.play,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<TextScenarioTemplate?> showOpeningEditor(
  BuildContext context, {
  TextScenarioTemplate? template,
  required List<TextStory> stories,
  required bool hasThirdParty,
}) => showStudioDialog<TextScenarioTemplate>(
  context: context,
  builder: (ctx) => _OpeningForm(
    template: template,
    stories: stories,
    hasThirdParty: hasThirdParty,
    save: (value) => Navigator.of(ctx).pop(value),
  ),
);

class _OpeningForm extends StatefulWidget {
  const _OpeningForm({
    super.key,
    required this.template,
    required this.stories,
    required this.save,
    this.play,
    this.hasThirdParty = true,
  });
  final TextScenarioTemplate? template;
  final List<TextStory> stories;
  final bool hasThirdParty;
  final ValueChanged<TextScenarioTemplate> save;
  final void Function(TextScenarioTemplate, TextStoryEngine)? play;

  @override
  State<_OpeningForm> createState() => _OpeningFormState();
}

class _OpeningFormState extends State<_OpeningForm> {
  late final base =
      widget.template ??
      const TextScenarioTemplate(
        id: '',
        mode: TextStoryMode.adventure,
        title: '',
        description: '',
        folder: '',
        genre: '',
        tags: '',
        memory: '',
        authorsNote: '',
        opening: '',
      );
  late var engine = base.preferredEngine;
  late var allowBoth = base.supportsOfficialNai && base.supportsThirdParty;
  late var icon = base.icon;
  int current = 0;
  final expanded = <int>{};
  late final sources = widget.stories
      .where(
        (s) =>
            s.mode == base.mode &&
            s.blocks.any((b) => b.activeText.trim().isNotEmpty),
      )
      .toList();
  bool get canUse =>
      widget.hasThirdParty || engine == TextStoryEngine.officialNai;
  late final title = TextEditingController(text: base.title);
  late final description = TextEditingController(text: base.description);
  late final genre = TextEditingController(text: base.genre);
  late final tags = TextEditingController(text: base.tags);
  late final memory = TextEditingController(text: base.memory);
  late final note = TextEditingController(text: base.authorsNote);
  late final board = TextEditingController(text: base.boardBlueprint);
  late final location = TextEditingController(
    text: base.adventureNotes.location,
  );
  late final items = TextEditingController(
    text: base.adventureNotes.items.join(', '),
  );
  late final greetings = [
    for (final s in base.allOpenings) TextEditingController(text: s),
  ];
  bool advanced = false;
  bool dirty = false;

  @override
  void dispose() {
    for (final field in [
      title,
      description,
      genre,
      tags,
      memory,
      note,
      board,
      location,
      items,
      ...greetings,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void fill(TextStory story) {
    title.text = story.title;
    current = 0;
    genre.text = story.genre;
    tags.text = story.tags;
    memory.text = story.memory;
    note.text = story.authorsNote;
    location.text = story.adventureNotes.location;
    items.text = story.adventureNotes.items.join(', ');
    greetings.first.text = story.blocks
        .firstWhere((b) => b.activeText.trim().isNotEmpty)
        .activeText;
    setState(() => dirty = true);
  }

  void save() {
    widget.save(
      base.copyWith(
        title: title.text.trim(),
        description: description.text.trim(),
        icon: icon,
        supportedEngines: [
          engine,
          if (allowBoth) ...TextStoryEngine.values.where((v) => v != engine),
        ],
        genre: genre.text.trim(),
        tags: tags.text.trim(),
        memory: memory.text,
        authorsNote: note.text,
        boardBlueprint: board.text,
        adventureNotes: base.adventureNotes.copyWith(
          location: location.text.trim(),
          items: items.text == base.adventureNotes.items.join(', ')
              ? null
              : items.text
                    .split(RegExp('[,，、]'))
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList(),
        ),
        opening: greetings.first.text,
        alternateOpenings: [
          for (final f in greetings.skip(1))
            if (f.text.trim().isNotEmpty) f.text,
        ],
      ),
    );
    if (mounted) setState(() => dirty = false);
  }

  void change(VoidCallback action) => setState(() {
    action();
    dirty = true;
  });

  Future<void> close() async {
    if (dirty && !await _confirmDiscard(context)) return;
    if (mounted) Navigator.of(context).pop();
  }

  Widget fillMenu(bool compact) {
    final l = context.l10n;
    return UiAnchoredMenu(
      right: true,
      items: [
        for (final source in sources)
          UiMenuItem(
            key: Key('opening-source-${source.id}'),
            label: source.title,
            leading: OpeningEngineMark(source.engine),
            subtitle:
                source.adventureNotes.location.isEmpty && source.genre.isEmpty
                ? null
                : [
                    source.adventureNotes.location,
                    source.genre,
                  ].where((s) => s.isNotEmpty).join(' · '),
            onTap: () async {
              if (dirty && !await _confirmDiscard(context)) return;
              if (mounted) fill(source);
            },
          ),
      ],
      trigger: (show) => UiBtn(
        key: const Key('opening-fill'),
        size: UiBtnSize.small,
        tone: UiBtnTone.ghost,
        tooltip: compact ? l.rpOpeningFill : null,
        onTap: sources.isEmpty ? null : show,
        children: [
          const UiGlyph(UiGlyphs.download),
          if (!compact) Text(l.rpOpeningFill),
          const UiGlyph(UiGlyphs.chevronDown, size: 12),
        ],
      ),
    );
  }

  Widget field(
    String label,
    TextEditingController controller, {
    int lines = 1,
    String? hint,
  }) {
    final c = context.ui;
    final input = TextStudioInputField(
      key: controller == title
          ? const Key('opening-name')
          : ObjectKey(controller),
      controller: controller,
      hint: hint,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 10,
      onChanged: (_) {
        if (!dirty || controller == title) setState(() => dirty = true);
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        Text(
          label,
          style: UiText.sans(13, color: c.ink, weight: FontWeight.w500),
        ),
        if (controller == title)
          Row(
            spacing: 8,
            children: [
              OpeningIcon(
                key: const Key('opening-icon-field'),
                template: base.copyWith(icon: icon),
                onChanged: (v) => change(() => icon = v),
              ),
              Expanded(child: input),
            ],
          )
        else
          input,
      ],
    );
  }

  void addGreeting([String text = '']) {
    change(() {
      current = greetings.length;
      greetings.add(TextEditingController(text: text));
    });
  }

  Future<void> removeGreeting() async {
    final l = context.l10n;
    if (!await confirmStudioAction(
          context,
          title: l.rpGreetingRemove,
          message: l.rpEditOpeningHint,
          confirmLabel: l.common_delete,
          glyph: UiGlyphs.trash,
        ) ||
        !mounted) {
      return;
    }
    final removed = greetings.removeAt(current);
    change(() {
      if (current == greetings.length) current--;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.dispose();
    });
  }

  Widget greeting(bool compact) {
    final l = context.l10n, c = context.ui;
    final ctrl = greetings[current];
    final count = greetings.length;
    String num(int n) => n.toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                spacing: 9,
                children: [
                  Flexible(
                    child: Text(
                      l.rpGreeting,
                      style: UiText.sans(
                        13,
                        color: c.ink,
                        weight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (current == 0 && !compact)
                    Text(
                      l.common_default,
                      style: UiText.sans(11, color: c.muted),
                    ),
                ],
              ),
            ),
            if (count > 1) ...[
              UiIconBox(
                key: const Key('opening-previous-line'),
                glyph: UiGlyphs.chevronLeft,
                tooltip: l.gwPrevPage,
                onTap: () => setState(() => current = (current - 1) % count),
              ),
              Text(
                '${num(current + 1)} / ${num(count)}',
                style: UiText.mono(11, color: c.muted),
              ),
              UiIconBox(
                key: const Key('opening-next-line'),
                glyph: UiGlyphs.chevronRight,
                tooltip: l.gwNextPage,
                onTap: () => setState(() => current = (current + 1) % count),
              ),
              Container(
                width: 1,
                height: 14,
                color: c.line,
                margin: const EdgeInsets.symmetric(horizontal: 3),
              ),
            ],
            UiBtn(
              key: const Key('opening-add-line'),
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: addGreeting,
              tooltip: compact ? l.rpAddGreeting : null,
              children: [
                const UiGlyph(UiGlyphs.plus),
                if (!compact) Text(l.rpAddGreeting),
              ],
            ),
            UiAnchoredMenu(
              right: true,
              items: [
                UiMenuItem(
                  label: l.settings_setAsDefault,
                  glyph: UiGlyphs.arrowUp,
                  enabled: current != 0,
                  onTap: () => change(() {
                    greetings.insert(0, greetings.removeAt(current));
                    current = 0;
                  }),
                ),
                UiMenuItem(
                  label: l.rpGreetingCopy,
                  glyph: UiGlyphs.copy,
                  onTap: () => addGreeting(ctrl.text),
                ),
                UiMenuItem(
                  label: l.common_delete,
                  glyph: UiGlyphs.trash,
                  enabled: count > 1,
                  divider: true,
                  danger: true,
                  onTap: removeGreeting,
                ),
              ],
              trigger: (show) => UiIconBox(
                key: const Key('opening-line-menu'),
                glyph: UiGlyphs.more,
                tooltip: l.rpGreeting,
                onTap: show,
              ),
            ),
          ],
        ),
        TextStudioInputField(
          key: ObjectKey(ctrl),
          controller: ctrl,
          minLines: 4,
          maxLines: 9,
          hint: l.rpGreetingHint,
          onChanged: (_) {
            if (!dirty) setState(() => dirty = true);
          },
        ),
        Align(
          alignment: Alignment.centerRight,
          child: ValueListenableBuilder(
            valueListenable: ctrl,
            builder: (_, v, _) => Text(
              l.writing_chars(v.text.characters.length.toString()),
              style: UiText.sans(11, color: c.faint),
            ),
          ),
        ),
      ],
    );
  }

  Widget section(
    int index,
    String glyph,
    String label,
    List<String> summary,
    List<Widget> Function() children,
  ) {
    final isOpen = expanded.contains(index);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: context.ui.line),
        UiBtn(
          key: Key('opening-section-$index'),
          tone: UiBtnTone.ghost,
          expand: true,
          onTap: () => setState(() {
            if (!expanded.remove(index)) expanded.add(index);
          }),
          children: [
            UiGlyph(glyph),
            Text(label),
            Expanded(
              child: Text(
                isOpen ? '' : summary.where((s) => s.isNotEmpty).join(' · '),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(11, color: context.ui.muted),
              ),
            ),
            UiGlyph(isOpen ? UiGlyphs.chevronUp : UiGlyphs.chevronDown),
          ],
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: children(),
            ),
          ),
      ],
    );
  }

  Widget form(bool compact) {
    final l = context.l10n, c = context.ui;
    final dialog = widget.play == null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (!dialog &&
            (widget.template == null || base.mode == TextStoryMode.story))
          Row(
            children: [
              if (base.mode == TextStoryMode.story)
                Text(
                  l.textStudio_modeStory,
                  style: UiText.sans(12, color: c.muted),
                ),
              const Spacer(),
              if (widget.template == null) fillMenu(compact),
            ],
          ),
        OpeningEnginePicker(
          value: engine,
          onChanged: (v) {
            if (engine != v) change(() => engine = v);
          },
        ),
        if (!canUse && widget.template == null)
          Text(
            l.textStudio_noThirdPartyModelsHint,
            style: UiText.sans(12, color: c.muted),
          ),
        field(l.rpOpeningName, title, hint: l.rpOpeningNameHint),
        greeting(compact),
        if (dialog)
          Align(
            alignment: Alignment.centerLeft,
            child: UiBtn(
              key: const Key('opening-more'),
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () => setState(() => advanced = !advanced),
              children: [
                Text(l.rpMoreSettings),
                UiGlyph(advanced ? UiGlyphs.chevronUp : UiGlyphs.chevronDown),
              ],
            ),
          ),
        if (!dialog || advanced) ...[
          if (base.mode == TextStoryMode.adventure)
            section(
              0,
              UiGlyphs.layers,
              l.rpInitialState,
              [
                location.text.trim(),
                if (items.text.trim().isNotEmpty) l.textStudio_inventory,
                if (board.text.trim().isNotEmpty) l.textStudio_tabBoard,
              ],
              () => [
                field(l.rpStartLocation, location, hint: l.rpStartLocationHint),
                field(l.textStudio_inventory, items, hint: l.rpStartItemsHint),
                field(
                  l.rpStartPanel,
                  board,
                  lines: 2,
                  hint: l.textStudio_scenarioBoardBlueprintHint,
                ),
              ],
            ),
          section(
            1,
            UiGlyphs.book,
            l.rpGuidance,
            [
              if (memory.text.trim().isNotEmpty) l.textStudio_tabMemory,
              if (note.text.trim().isNotEmpty) l.rpStartNote,
            ],
            () => [
              field(
                l.textStudio_tabMemory,
                memory,
                lines: 3,
                hint: l.rpStartMemoryHint,
              ),
              field(l.rpStartNote, note, lines: 2, hint: l.rpStartNoteHint),
            ],
          ),
          section(
            2,
            UiGlyphs.tag,
            l.rpTemplateInfo,
            [
              genre.text.trim(),
              if (allowBoth)
                l.textStudio_scenarioEngineBoth
              else if (engine == TextStoryEngine.officialNai)
                'NAI'
              else
                'Pi',
            ],
            () => [
              field(
                l.gwShelfDescription,
                description,
                lines: 2,
                hint: l.textStudio_scenarioDescHint,
              ),
              Row(
                spacing: 12,
                children: [
                  Expanded(child: field(l.rpStartGenre, genre)),
                  Expanded(child: field(l.rpStartTags, tags)),
                ],
              ),
              UiBtn(
                key: const Key('opening-allow-both'),
                expand: true,
                tone: UiBtnTone.ghost,
                onTap: () => change(() => allowBoth = !allowBoth),
                children: [
                  UiSwitch(value: allowBoth),
                  Expanded(child: Text(l.rpBothEngines)),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final valid = dirty && title.text.trim().isNotEmpty;
    final play = widget.play;
    final template = widget.template;
    final use = template == null && canUse && play == null;
    final button = UiBtn(
      key: const Key('opening-save'),
      tone: UiBtnTone.solid,
      onTap: valid ? save : null,
      children: [
        const UiGlyph(UiGlyphs.check),
        Text(use ? l.rpSaveUse : l.common_save),
      ],
    );
    if (play == null) {
      final compact = MediaQuery.sizeOf(context).width < 540;
      return PopScope<TextScenarioTemplate>(
        canPop: !dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) close();
        },
        child: StudioDialogFrame(
          key: const Key('rp-opening-editor'),
          title: template == null ? l.rpNewOpening : l.rpEditOpening,
          width: 608,
          closeTooltip: l.common_close,
          onClose: close,
          headerTrailing: sources.isEmpty ? null : fillMenu(compact),
          body: SingleChildScrollView(child: form(compact)),
          footerLeading: compact ? null : Text(l.rpExistingUnchanged),
          actions: [
            UiBtn(
              key: const Key('opening-back'),
              onTap: close,
              tone: UiBtnTone.ghost,
              children: [Text(l.common_cancel)],
            ),
            button,
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (_, bounds) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          form(bounds.maxWidth < 480),
          Divider(height: 1, color: c.line),
          Text(l.rpEditOpeningHint, style: UiText.sans(12, color: c.muted)),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (template != null && !dirty)
                for (final e in template.supportedEngines)
                  UiBtn(
                    onTap: () => play(template, e),
                    children: [
                      const UiGlyph(UiGlyphs.arrowRight),
                      Text(
                        e == TextStoryEngine.thirdParty
                            ? l.textStudio_scenarioLaunchPi
                            : l.textStudio_scenarioLaunchNai,
                      ),
                    ],
                  ),
              button,
            ],
          ),
        ],
      ),
    );
  }
}
