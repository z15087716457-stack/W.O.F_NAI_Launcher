import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/pill_document_editor.dart';
import '../../data/models/prompt_block/pill_document.dart';
import '../providers/pill_workspace_provider.dart';
import '../providers/prompt_block_library_provider.dart';

/// 计算将一段纯文本词条插入到 [existing] 的 [offset] 处所需的替换区间与文本，
/// 自动补齐前后逗号与空格、避免双逗号/粘连词。
({int start, int end, String text}) formatPromptTextInsertion(
  String existing,
  int offset,
  String rawSnippet,
) {
  final snippet = PillDocumentEditor.stripMarkers(rawSnippet).trim();
  final safe = offset.clamp(0, existing.length);
  if (snippet.isEmpty) return (start: safe, end: safe, text: '');

  var start = safe;
  final leftRaw = existing.substring(0, safe);
  final leftTrimmed = leftRaw.trimRight();
  String prefix;
  if (leftTrimmed.isEmpty) {
    prefix = '';
  } else if (leftTrimmed.endsWith(',') || leftTrimmed.endsWith('，')) {
    prefix = (leftRaw.endsWith(' ') || leftRaw.endsWith('\n')) ? '' : ' ';
  } else if (leftRaw.endsWith('\n')) {
    prefix = '';
  } else if (RegExp(r'[(\[\{|]$').hasMatch(leftTrimmed)) {
    prefix = '';
  } else {
    start = leftTrimmed.length;
    prefix = ', ';
  }

  final rightRaw = existing.substring(safe);
  final rightTrimmed = rightRaw.trimLeft();
  String suffix;
  if (rightTrimmed.isEmpty) {
    suffix = '';
  } else if (RegExp(r'^[,，\n|)\]\}]').hasMatch(rightTrimmed)) {
    suffix = '';
  } else {
    suffix = rightRaw.startsWith(' ') ? ',' : ', ';
  }

  return (start: start, end: safe, text: '$prefix$snippet$suffix');
}

/// 以纯文本展开方式将块插入当前光标处；双面块的另一侧同步展开追加到配对提示词框末尾。
/// 返回当前框更新后的新光标位置（绝对 offset）。
int insertPromptBlockAsText(
  WidgetRef ref, {
  required String scope,
  required int offset,
  required String blockId,
  PillTempContent? temp,
}) => insertPromptBlockAsTextWithReader(
  ref.read,
  scope: scope,
  offset: offset,
  blockId: blockId,
  temp: temp,
);

/// Shared plain-text block insertion semantics.
int insertPromptBlockAsTextWithReader(
  T Function<T>(ProviderListenable<T>) read, {
  required String scope,
  required int offset,
  required String blockId,
  PillTempContent? temp,
}) {
  final block = read(
    promptBlockLibraryNotifierProvider,
  ).valueOrNull?.blockById(blockId);
  final posContent = PillDocumentEditor.stripMarkers(
    temp?.content ?? block?.content ?? '',
  ).trim();
  final negContent = PillDocumentEditor.stripMarkers(
    temp?.negativeContent ?? block?.negativeContent ?? '',
  ).trim();
  if (posContent.isEmpty && negContent.isEmpty) return offset;

  final countBlockId = temp == null && blockId.isNotEmpty ? blockId : null;

  if (negContent.isEmpty) {
    return read(pillWorkspaceProvider(scope).notifier).insertPlainTextAt(
      offset: offset,
      content: posContent,
      blockId: countBlockId,
    );
  }

  String? positiveScope;
  String? negativeScope;
  if (scope == PillScopes.main || scope == PillScopes.negative) {
    positiveScope = PillScopes.main;
    negativeScope = PillScopes.negative;
  } else {
    final match = RegExp(r'^char:(.+):(pos|neg)$').firstMatch(scope);
    if (match != null) {
      final characterId = match.group(1)!;
      positiveScope = PillScopes.charPos(characterId);
      negativeScope = PillScopes.charNeg(characterId);
    }
  }
  if (positiveScope == null || negativeScope == null) {
    return read(pillWorkspaceProvider(scope).notifier).insertPlainTextAt(
      offset: offset,
      content: posContent.isNotEmpty ? posContent : negContent,
      blockId: countBlockId,
    );
  }

  final activePositive = scope == positiveScope;
  var newCaret = offset;
  var counted = false;
  if (posContent.isNotEmpty) {
    final lane = pillWorkspaceProvider(positiveScope);
    final posOffset = activePositive
        ? offset
        : read(lane).document.text.length;
    final after = read(lane.notifier).insertPlainTextAt(
      offset: posOffset,
      content: posContent,
      blockId: countBlockId,
    );
    if (activePositive) newCaret = after;
    counted = true;
  }
  final negLane = pillWorkspaceProvider(negativeScope);
  final negOffset = activePositive
      ? read(negLane).document.text.length
      : offset;
  final afterNeg = read(negLane.notifier).insertPlainTextAt(
    offset: negOffset,
    content: negContent,
    blockId: counted ? null : countBlockId,
    countUse: !counted,
  );
  if (!activePositive) newCaret = afterNeg;
  return newCaret;
}

/// 在当前光标处插入块。双面块的另一侧放入配对提示词框末尾。
/// 返回当前框光标应前进的字符数；一次用户操作只计一次使用次数。
int insertPromptBlockBundle(
  WidgetRef ref, {
  required String scope,
  required int offset,
  required String blockId,
  PillTempContent? temp,
}) => insertPromptBlockBundleWithReader(
  ref.read,
  scope: scope,
  offset: offset,
  blockId: blockId,
  temp: temp,
);

/// Shared insertion semantics for both widgets and the Agent provider binding.
int insertPromptBlockBundleWithReader(
  T Function<T>(ProviderListenable<T>) read, {
  required String scope,
  required int offset,
  required String blockId,
  PillTempContent? temp,
}) {
  final block = read(
    promptBlockLibraryNotifierProvider,
  ).valueOrNull?.blockById(blockId);
  final negative = temp != null
      ? temp.negativeContent?.isNotEmpty == true
      : block?.negativeContent.isNotEmpty == true;
  if (!negative) {
    read(
      pillWorkspaceProvider(scope).notifier,
    ).insertBlockAt(offset: offset, blockId: blockId, temp: temp);
    return 1;
  }

  String? positiveScope;
  String? negativeScope;
  if (scope == PillScopes.main || scope == PillScopes.negative) {
    positiveScope = PillScopes.main;
    negativeScope = PillScopes.negative;
  } else {
    final match = RegExp(r'^char:(.+):(pos|neg)$').firstMatch(scope);
    if (match != null) {
      final characterId = match.group(1)!;
      positiveScope = PillScopes.charPos(characterId);
      negativeScope = PillScopes.charNeg(characterId);
    }
  }
  if (positiveScope == null || negativeScope == null) {
    read(
      pillWorkspaceProvider(scope).notifier,
    ).insertBlockAt(offset: offset, blockId: blockId, temp: temp);
    return 1;
  }

  final hasPositive = (temp?.content ?? block!.content).isNotEmpty;
  final bundleId = const Uuid().v4();
  final rollScopeMask = hasPositive ? 1 : 2;
  final activePositive = scope == positiveScope;
  var counted = false;
  if (hasPositive) {
    final lane = pillWorkspaceProvider(positiveScope);
    final document = read(lane).document;
    read(lane.notifier).insertBlockAt(
      offset: activePositive ? offset : document.text.length,
      blockId: blockId,
      temp: temp,
      bundleId: bundleId,
      rollScopeMask: rollScopeMask,
    );
    counted = true;
  }
  final lane = pillWorkspaceProvider(negativeScope);
  final document = read(lane).document;
  read(lane.notifier).insertBlockAt(
    offset: activePositive ? document.text.length : offset,
    blockId: blockId,
    temp: temp,
    useNegativeContent: true,
    countUse: !counted,
    bundleId: bundleId,
    rollScopeMask: rollScopeMask,
  );
  return activePositive ? (hasPositive ? 1 : 0) : 1;
}
