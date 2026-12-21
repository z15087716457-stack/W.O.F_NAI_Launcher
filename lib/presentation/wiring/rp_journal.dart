import 'package:flutter/material.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_lib_controls.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_inputs.dart';
import '../ui/kit/ui_text.dart';
import '../providers/text_studio/text_studio_provider.dart';

Future<void> openRpJournal(
  BuildContext context,
  TextStudioController controller,
) async {
  controller.syncStoryClock();
  final original = controller.currentJournalStory;
  if (original == null) return;
  await showStudioDialog<void>(
    context: context,
    builder: (ctx) => rpJournalFrame(ctx, original, controller: controller),
  );
}

Widget rpJournalFrame(
  BuildContext context,
  TextStory original, {
  TextStudioController? controller,
}) {
  final l = context.l10n, c = context.ui;
  var query = '', note = '';
  String? edit;
  String? selected;
  var page = 0;
  return StatefulBuilder(
    builder: (ctx, rebuild) {
      final story = controller == null
          ? original
          : controller.currentJournalStory;
      if (story == null || story.id != original.id) {
        return const SizedBox.shrink();
      }
      final run = story.rp;
      final journal = run.publicMemories
          .where((m) => m['past'] != true)
          .toList();
      final actions = rpRows(
        run.rules['actions'],
      ).where((a) => a['hidden'] != true || run.allows(a)).toList();
      Widget title(String name) => Text(
        name,
        style: UiText.sans(15, color: c.ink, weight: FontWeight.w600),
      );
      Widget label(String value) =>
          Text(value, style: UiText.sans(13, color: c.muted, height: 1.55));
      Widget button(String text, VoidCallback? tap) => UiBtn(
        onTap: tap,
        children: [
          Flexible(
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      );
      final source =
          selected ??
          (story.blocks.isEmpty ? '' : TextWorldline.key(story.blocks.last));
      return StudioDialogFrame(
        width: 576,
        title: l.rpwJournal,
        subtitle: run.rules['clock'] == null || run.rules['clock'] == 'off'
            ? story.title
            : '${story.title}   ·   ${run.clock}',
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, n) in [
                    l.rpwRecap,
                    l.rpwState,
                    l.rpwRemember,
                  ].indexed)
                    UiBtn(
                      tone: i == page ? UiBtnTone.solid : UiBtnTone.ghost,
                      onTap: () => rebuild(() => page = i),
                      children: [Text(n)],
                    ),
                ],
              ),
              if (run.ending.isNotEmpty) ...[
                title('${l.rpwEnding} · ${run.ending['name']}'),
                label(run.ending['summary'] as String? ?? ''),
                if (run.ending['script'] is String)
                  label(
                    TextNarrativeStageParser.stripNarrativeStageMarkup(
                      run.ending['script'] as String,
                    ),
                  ),
              ],
              if (page == 0) ...[
                for (final g in rpRows(run.data['goals']))
                  if (g['visibility'] == 'public' ||
                      (g['visibility'] == 'discover' &&
                          g['status'] != null &&
                          g['status'] != 'hidden'))
                    label(
                      "${g['name']}  ·  ${switch (g['status']) {
                        'completed' => l.toast_titleSuccess,
                        'active' => l.ag_chatRunning,
                        'failed' => l.ag_stepFailed,
                        'abandoned' => l.rpwSimAbandon,
                        'hidden' => l.mp_hide,
                        _ => '•',
                      }}",
                    ),
                if (run.turn > 12)
                  for (final chapter in run.chapters(publicOnly: true).reversed)
                    if (chapter['number'] * 12 < run.turn) ...[
                      title('${l.rpwChapter} ${chapter['number']}'),
                      label(chapter['summary'] as String),
                      button(
                        l.rpwSource,
                        () => rebuild(() {
                          selected = chapter['start'] as String;
                          page = 2;
                        }),
                      ),
                    ],
                if (journal.isEmpty && story.blocks.isNotEmpty)
                  label(
                    TextNarrativeStageParser.stripNarrativeStageMarkup(
                      story.blocks.last.activeText,
                    ),
                  ),
                for (final m in journal.reversed.take(15)) ...[
                  label(m['text'] as String),
                  Wrap(
                    spacing: 5,
                    children: [
                      button(
                        l.rpwSource,
                        () => rebuild(() {
                          selected = m['source'] as String;
                          page = 2;
                        }),
                      ),
                      if (m['user'] == true)
                        button(
                          l.stageRpEdit,
                          () => rebuild(() {
                            selected = m['source'] as String;
                            edit = m['id'] as String;
                            note = m['text'] as String;
                            page = 2;
                          }),
                        ),
                    ],
                  ),
                ],
              ],
              if (page == 1) ...[
                for (final e in run.specs.entries)
                  if (rpMap(e.value)['private'] != true)
                    label(
                      '${rpMap(e.value)['name'] ?? e.key}   ${run.values[e.key]}',
                    ),
                for (final a in actions) ...[
                  button(
                    a['name'] as String,
                    !run.closed && run.allows(a)
                        ? () {
                            final ok = controller!.applyRpAction(
                              story.id,
                              a['id'] as String,
                              run.version,
                            );
                            if (ok && a['narrate'] == true) {
                              Navigator.pop(ctx);
                              return;
                            }
                            rebuild(() {
                              page = 1;
                            });
                          }
                        : null,
                  ),
                  if (!run.allows(a))
                    label(a['hint'] as String? ?? l.rpwLocked),
                ],
                if (run.specs.isEmpty && actions.isEmpty) label(l.rpwNothing),
              ],
              if (page == 2) ...[
                UiTextInput(
                  value: query,
                  hint: l.rpwFind,
                  onChanged: (v) => rebuild(() {
                    query = v;
                    selected = null;
                  }),
                ),
                for (final b
                    in story.blocks.reversed
                        .where(
                          (b) =>
                              !b.source.isOoc &&
                              (selected == null
                                  ? b.activeText.toLowerCase().contains(
                                      query.toLowerCase(),
                                    )
                                  : TextWorldline.key(b) == selected),
                        )
                        .take(16)) ...[
                  label(
                    TextNarrativeStageParser.stripNarrativeStageMarkup(
                      b.activeText,
                    ),
                  ),
                  button(
                    l.rpwRemember,
                    () => rebuild(() {
                      selected = TextWorldline.key(b);
                      final text =
                          TextNarrativeStageParser.stripNarrativeStageMarkup(
                            b.activeText,
                          );
                      note = text.substring(0, text.length.clamp(0, 1600));
                      edit = null;
                    }),
                  ),
                ],
                UiTextInput(
                  key: ValueKey((selected, edit)),
                  value: note,
                  hint: l.rpwRemember,
                  onChanged: (v) => note = v,
                ),
                button(l.common_save, () {
                  if (note.trim().isEmpty || note.length > 1600) return;
                  controller!.rememberRpNote(
                    story.id,
                    source,
                    note,
                    id: edit,
                    quote: selected != null,
                  );
                  rebuild(() {
                    page = 0;
                    note = '';
                    edit = null;
                    selected = null;
                  });
                }),
              ],
            ],
          ),
        ),
      );
    },
  );
}
