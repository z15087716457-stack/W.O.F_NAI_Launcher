import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../ui/agent/agent_contract.dart';

/// The loaded part of the current branch, including its compaction markers.
List<AgentHistoryEntry> agentHistoryEntries(
  List<AgentTurn> turns, {
  int userOffset = 0,
}) {
  final l = currentL10n;
  final entries = <AgentHistoryEntry>[];
  var number = userOffset;
  for (final t in turns) {
    void add(
      AgentHistoryKind kind,
      String title,
      String subtitle, {
      int? index,
      DateTime? at,
      AgentCompactionBlock? compact,
    }) {
      entries.add(
        AgentHistoryEntry(
          id: compact?.entryId == null
              ? '${t.id}/history/${index ?? 'user'}'
              : '${t.id}/compact/${compact!.entryId}',
          turnId: t.id,
          kind: kind,
          title: title,
          subtitle: subtitle,
          at: at ?? t.user.at,
          number: kind == AgentHistoryKind.user ? ++number : null,
          blockIndex: index,
          auto: compact?.auto ?? false,
          tokensBefore: compact?.tokensBefore,
          sourceId: compact?.entryId ?? (index == null ? t.user.entryId : null),
        ),
      );
    }

    final blocks = t.reply?.blocks ?? <AgentBlock>[];
    // Pi places a retained leading summary in the first post-compaction turn.
    for (final (i, b) in blocks.indexed) {
      if (b is AgentCompactionBlock &&
          (b.at == null || !b.at!.isAfter(t.user.at))) {
        entries.add(
          AgentHistoryEntry(
            id: '${t.id}/compact/${b.entryId ?? i}',
            turnId: t.id,
            kind: AgentHistoryKind.compaction,
            title: b.summary,
            at: b.at,
            blockIndex: i,
            auto: b.auto,
            tokensBefore: b.tokensBefore,
            sourceId: b.entryId,
          ),
        );
      }
    }
    if (t.user.text.isNotEmpty || t.user.images.isNotEmpty) {
      add(
        AgentHistoryKind.user,
        t.user.text.isEmpty ? l.ag_historyImageMessage : t.user.text,
        '',
      );
    }
    for (final (index, b) in blocks.indexed) {
      switch (b) {
        case AgentAnsweredQuestionsBlock():
          add(
            AgentHistoryKind.questions,
            b.questions.map((q) => q.question).join(' · '),
            b.questions.map((q) => l.ag_historyAnswer(q.answer)).join(' · '),
            index: index,
            at: b.at,
          );
        case AgentPromptSetBlock():
          add(
            AgentHistoryKind.card,
            b.data?.title ?? l.ag_historyPromptSet,
            b.data == null
                ? l.ag_historyPromptSet
                : '${b.data!.items.length} ${b.data!.unit}',
            index: index,
          );
        case AgentImagesBlock():
          add(
            AgentHistoryKind.card,
            l.ag_historyImages(b.images.length),
            '',
            index: index,
          );
        case AgentDiffBlock() ||
            AgentParamBlock() ||
            AgentPositionBlock() ||
            AgentSettingsBlock() ||
            AgentGalleryBlock() ||
            AgentChangeSummaryBlock():
          add(
            AgentHistoryKind.card,
            switch (b) {
              AgentDiffBlock() => l.ag_historyPromptChange,
              AgentParamBlock() => l.ag_historyParams,
              AgentPositionBlock() => l.ag_historyPositions,
              AgentSettingsBlock() => l.ag_historySettings,
              AgentGalleryBlock() => l.ag_historyGallery,
              _ => l.ag_historyChanges,
            },
            '',
            index: index,
          );
        case AgentCompactionBlock():
          if (b.at != null && b.at!.isAfter(t.user.at)) {
            add(
              AgentHistoryKind.compaction,
              b.summary,
              '',
              index: index,
              at: b.at,
              compact: b,
            );
          }
        default:
          break;
      }
    }
  }
  return entries;
}

List<AgentHistoryEntry> agentHistoryIndexEntries(
  String chatId,
  List<Map<String, dynamic>> rows,
) {
  final l = currentL10n;
  return [
    for (final (index, row) in rows.indexed)
      if (_indexEntry(chatId, row, index, l) case final entry?) entry,
  ];
}

AgentHistoryEntry? _indexEntry(
  String chatId,
  Map<String, dynamic> row,
  int index,
  AppLocalizations l,
) {
  final source = row['entryId'] as String;
  final turn = '$chatId/turn/${row['turn']}';
  final time = row['at'] as num?;
  final at = time == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(time.toInt());
  final text = row['text'] as String? ?? '';
  final kind = switch (row['kind']) {
    'user' => AgentHistoryKind.user,
    'questions' => AgentHistoryKind.questions,
    'compaction' => AgentHistoryKind.compaction,
    _ => AgentHistoryKind.card,
  };
  final userText = kind == AgentHistoryKind.user
      ? stripAgentAttachmentManifest(text)
      : '';
  if (kind == AgentHistoryKind.user &&
      userText.isEmpty &&
      row['images'] != true) {
    return null;
  }
  final answers = row['answers'] as List? ?? const [];
  final title = switch (row['kind']) {
    'user' => userText.isEmpty ? l.ag_historyImageMessage : userText,
    'compaction' => text,
    'questions' => answers.map((answer) => answer['question']).join(' · '),
    'promptSet' => text.isEmpty ? l.ag_historyPromptSet : text,
    'images' => l.ag_historyImages(row['images'] as int),
    'changes' => l.ag_historyChanges,
    'gallery' => l.ag_historyGallery,
    'settings' => l.ag_historySettings,
    _ => throw StateError('Unknown Agent history index entry'),
  };
  return AgentHistoryEntry(
    id: switch (kind) {
      AgentHistoryKind.user => '$turn/history/user',
      AgentHistoryKind.compaction => '$turn/compact/$source',
      _ => '$turn/history/$source/$index',
    },
    turnId: turn,
    sourceId: source,
    kind: kind,
    title: title,
    subtitle: answers
        .map((answer) => l.ag_historyAnswer(answer['answer'] as String))
        .join(' · '),
    at: at,
    number: row['number'] as int?,
    tokensBefore: row['tokensBefore'] as int?,
  );
}
