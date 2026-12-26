import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../data/models/prompt_block/prompt_block.dart';

import '../../core/services/desktop_app_shutdown_service.dart';
import '../../core/storage/pill_workspace_storage.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/draft_history.dart';
import '../../core/utils/pill_document_editor.dart';
import '../../core/utils/pill_roll_engine.dart';
import '../../data/models/prompt_block/pill_document.dart';
import 'prompt_block_library_provider.dart';
import 'pill_roll_coordinator.dart';
import 'style_explore/deep_round_roll_guard.dart';
import '../utils/prompt_block_bundle_insertion.dart';
import '../utils/prompt_block_bundle_undo.dart';
import '../utils/prompt_block_instance_bundle.dart';

/// 药丸工作区状态：文档 + 最近一次投影结果。
///
/// 投影缓存在状态里，使 [PillWorkspaceNotifier.syncFromPlainText]
/// 无需接触块库即可做等价判断；文档每次变更时重算投影。
class PillWorkspaceState {
  const PillWorkspaceState({required this.document, required this.projection});

  final PillDocument document;

  /// 按当前块库内容展开后的完整提示词。
  final String projection;

  PillWorkspaceState copyWith({PillDocument? document, String? projection}) {
    return PillWorkspaceState(
      document: document ?? this.document,
      projection: projection ?? this.projection,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PillWorkspaceState &&
      other.document == document &&
      other.projection == projection;

  @override
  int get hashCode => Object.hash(document, projection);
}

final pillWorkspaceStorageProvider = Provider<PillWorkspaceStorage>((ref) {
  final storage = PillWorkspaceStorage();
  final unregister = DesktopAppShutdownService.registerCleanup(
    storage.flush,
    name: 'Pill workspace storage',
  );
  ref.onDispose(unregister);
  return storage;
});

/// Observers can notice document-only edits without initializing unopened lanes.
final pillWorkspaceRevisionProvider = StateProvider<int>((ref) => 0);

/// 药丸工作区 scope 集中定义（P3 多 lane）。
abstract final class PillScopes {
  /// 生成页正向主提示词。
  static const String main = 'main';

  /// 生成页负向（UC）框。
  static const String negative = 'negative';

  /// 角色框正向：char:<characterId>:pos
  static String charPos(String characterId) => 'char:$characterId:pos';

  /// 角色框负向：char:<characterId>:neg
  static String charNeg(String characterId) => 'char:$characterId:neg';
}

/// 药丸编辑器「活动插入目标」：最近一次 caret/焦点变化所在的
/// (scope, caret)。块库面板点击插入按此路由；null = 尚未聚焦过任何
/// 药丸框，插入到主提示词文本末尾。
final pillActiveEditorTargetProvider =
    StateProvider<({String scope, int caret})?>((ref) => null);

/// 药丸工作区（P3 起按 scope 分 lane：正向/负向/角色框各自独立文档）。
///
/// keep-alive（非 autoDispose）：切换 正面/UC tab 会卸载编辑器，
/// 墓碑缓存与文档实例必须活过 tab 切换，否则剪切→切 tab→粘贴 变失效块。
/// 块内容从块库 provider 实时解析，库编辑即时反映到投影。
class PillWorkspaceNotifier extends FamilyNotifier<PillWorkspaceState, String> {
  late DraftHistory<PillDocument> _history;
  late PillWorkspaceStorage _storage;
  int _historyBatchDepth = 0;
  String? _batchTransactionId;
  bool _hasStoredOrEditedState = false;
  static const Duration _typingPersistDebounce = Duration(milliseconds: 300);
  Timer? _persistTimer;
  PillDocument? _pendingPersistDocument;
  int? _pendingPersistGeneration;
  int _projectionSyncCounter = 0;
  int? _pendingProjectionSyncToken;
  bool _needsCharacterFlush = false;
  bool _disposed = false;

  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;
  int? get currentHistoryCaret => _history.currentCaret;
  String? get currentTransactionId => _history.currentTransactionId;
  String? get nextRedoTransactionId => _history.nextRedoTransactionId;

  String? get _activeTransactionId =>
      ref.read(promptBlockTransactionCoordinatorProvider).activeTransactionId;

  /// Records that [projection] has been handed off to external prompt/character
  /// state so shutdown will not re-push a stale projection over later writes.
  void markProjectionSynced(
    String projection, {
    bool characterSavePending = false,
  }) {
    if (_disposed) return;
    if (state.projection == projection) {
      _pendingProjectionSyncToken = null;
    }
    if (characterSavePending) {
      _needsCharacterFlush = true;
    }
  }

  /// Leaving an editor ends its typing burst without discarding lane history.
  void closeTypingGroup() {
    _history.closeGroup();
    final syncToken = _pendingProjectionSyncToken;
    final capturedProjection = state.projection;
    flushPendingPersist();
    if (syncToken != null) {
      // PromptPillEditor may blur, deactivate, or switch scopes before its
      // post-frame callback runs; schedule a microtask fallback so the latest
      // projection still reaches generation/character state without mutating
      // providers synchronously during deactivate/didUpdateWidget.
      Future.microtask(() {
        if (_disposed || _pendingProjectionSyncToken != syncToken) return;
        if (hasUnresolvedLibraryBlocks) return;
        if (state.projection != capturedProjection) return;
        PillRollCoordinator.syncLaneProjectionIfPresent(
          ref,
          arg,
          capturedProjection,
          flushPrompt: arg == PillScopes.main || arg == PillScopes.negative,
        );
      });
    } else if (arg == PillScopes.main || arg == PillScopes.negative) {
      ref.read(pillRollCoordinatorProvider).flushPromptPersist();
    }
  }

  /// Immediately persists any debounced typing draft for this lane.
  void flushPendingPersist() {
    unawaited(flushPendingPersistAsync());
  }

  /// Immediately persists any debounced typing draft and awaits in-flight
  /// storage writes for this lane.
  Future<void> flushPendingPersistAsync() async {
    while (true) {
      _persistTimer?.cancel();
      _persistTimer = null;
      final pending = _pendingPersistDocument;
      final expectedGen = _pendingPersistGeneration;
      _pendingPersistDocument = null;
      _pendingPersistGeneration = null;
      if (pending != null) {
        await _persistNow(pending, expectedGeneration: expectedGen);
        continue;
      }
      await _storage.flush(scope: arg);
      if (_pendingPersistDocument == null) return;
    }
  }

  /// Shutdown flush registered with [DesktopAppShutdownService].
  ///
  /// Flushes debounced pill documents, awaits in-flight storage writes, and
  /// commits any unsynced projection before Hive boxes close.
  Future<void> flushForShutdown() async {
    if (_disposed) return;
    final hadPendingDoc = _pendingPersistDocument != null;
    await flushPendingPersistAsync();
    if (_disposed) return;
    final hadUnsyncedProjection = _pendingProjectionSyncToken != null;
    final shouldSyncProjection =
        hadUnsyncedProjection && !hasUnresolvedLibraryBlocks;
    final needsCharFlush =
        _needsCharacterFlush || hadPendingDoc || shouldSyncProjection;
    final projection = state.projection;
    if (hadPendingDoc || shouldSyncProjection || _needsCharacterFlush) {
      _needsCharacterFlush = false;
      await PillRollCoordinator.flushLaneProjection(
        ref,
        arg,
        projection,
        syncProjection: shouldSyncProjection,
        flushCharacterStore: needsCharFlush,
      );
    }
  }

  /// A compound document operation (for example selection → block) is one
  /// history step, even when existing insertion helpers perform several writes.
  void editAsSingleStep(
    VoidCallback edit, {
    int? beforeCaret,
    int? afterCaret,
  }) {
    _history.closeGroup();
    if (beforeCaret != null) _history.setCurrentCaret(beforeCaret);
    if (_historyBatchDepth == 0) {
      _batchTransactionId = null;
    }
    _historyBatchDepth++;
    try {
      edit();
    } finally {
      _historyBatchDepth--;
      if (_historyBatchDepth == 0) {
        final txId = _activeTransactionId ?? _batchTransactionId;
        _batchTransactionId = null;
        _history.record(state.document, transactionId: txId, caret: afterCaret);
      }
    }
  }

  void undo() {
    final txId = _history.currentTransactionId;
    final document = _history.undo();
    if (document == null) return;
    _apply(document, recordHistory: false);
    if (!hasUnresolvedLibraryBlocks) {
      PillRollCoordinator.syncLaneProjectionIfPresent(
        ref,
        arg,
        state.projection,
      );
    }
    if (txId != null) {
      _syncPeerHistory(txId, redo: false);
    }
  }

  void redo() {
    final txId = _history.nextRedoTransactionId;
    final document = _history.redo();
    if (document == null) return;
    _apply(document, recordHistory: false);
    if (!hasUnresolvedLibraryBlocks) {
      PillRollCoordinator.syncLaneProjectionIfPresent(
        ref,
        arg,
        state.projection,
      );
    }
    if (txId != null) {
      _syncPeerHistory(txId, redo: true);
    }
  }

  void _syncPeerHistory(String txId, {required bool redo}) {
    final peerScope = peerPromptScope(arg);
    if (peerScope == null) return;
    final peerProvider = pillWorkspaceProvider(peerScope);
    if (!ref.exists(peerProvider)) return;
    final peer = ref.read(peerProvider.notifier);
    if (redo) {
      peer._applyPeerRedo(txId);
    } else {
      peer._applyPeerUndo(txId);
    }
  }

  void _applyPeerUndo(String txId) {
    if (_history.currentTransactionId != txId) return;
    final document = _history.undo();
    if (document == null) return;
    _apply(document, recordHistory: false);
    if (!hasUnresolvedLibraryBlocks) {
      PillRollCoordinator.syncLaneProjectionIfPresent(
        ref,
        arg,
        state.projection,
      );
    }
  }

  void _applyPeerRedo(String txId) {
    if (_history.nextRedoTransactionId != txId) return;
    final document = _history.redo();
    if (document == null) return;
    _apply(document, recordHistory: false);
    if (!hasUnresolvedLibraryBlocks) {
      PillRollCoordinator.syncLaneProjectionIfPresent(
        ref,
        arg,
        state.projection,
      );
    }
  }

  /// 最近被移除实例的墓碑缓存（marker → 实例快照）。
  ///
  /// 剪切/删除会让标记字符从文本消失、实例被对账移除；此后若同一字符
  /// 又被粘贴回来（剪贴板带着它），在 [setText] 里复活实例，
  /// 避免显示为「失效块」。仅内存、重启不保留，FIFO 上限 64。
  final Map<String, PillInstance> _tombstones = {};
  static const int _tombstoneCapacity = 64;

  /// 全局随机数源（roll 不可复现是特性：复现链 = currentRoll 快照 +
  /// 生成图元数据 + nai_fill.py 回填，不做种子系统）。
  /// 测试可替换为 seeded Random 锁定确定性。
  @visibleForTesting
  static Random rng = Random();

  /// 活跃 lane 注册表（P2.5）：roll 协调器据此枚举各工作区。
  /// keep-alive 家族实例一旦建立即常驻；角色删除走 [forgetScope] 摘除。
  static final Set<String> activeScopes = <String>{};
  static final Map<String, Set<PillWorkspaceNotifier>> _liveNotifiers = {};

  /// 从注册表摘除 lane（角色删除/清空时随 `deleteScope` 一并调用）。
  ///
  /// 同时取消该 scope 尚未落盘的防抖写入，避免已删角色在定时器到期或退出刷盘时复活。
  static void forgetScope(String scope) {
    activeScopes.remove(scope);
    final group = _liveNotifiers[scope];
    if (group != null) {
      for (final notifier in List.of(group)) {
        notifier._cancelPendingForDeletedScope();
      }
    }
  }

  void _cancelPendingForDeletedScope() {
    _persistTimer?.cancel();
    _persistTimer = null;
    _pendingPersistDocument = null;
    _pendingPersistGeneration = null;
    _pendingProjectionSyncToken = null;
    _needsCharacterFlush = false;
  }

  @override
  PillWorkspaceState build(String scope) {
    _disposed = false;
    _batchTransactionId = null;
    _pendingPersistDocument = null;
    _pendingPersistGeneration = null;
    _pendingProjectionSyncToken = null;
    _needsCharacterFlush = false;
    activeScopes.add(scope);
    _liveNotifiers
        .putIfAbsent(scope, () => <PillWorkspaceNotifier>{})
        .add(this);
    // 块定义编辑后，未挂载的负面/角色编辑器也要立即更新投影；
    // 冷启动块库就绪后补物化与同步，避免未就绪期缺词投影覆写存档。
    ref.listen(promptBlockLibraryNotifierProvider, (previous, next) {
      if (next.valueOrNull == null) return;
      // Refreshing an already resolved library must not flush an unrelated
      // draft edit in the middle of an Agent version check.
      final resolving =
          previous?.valueOrNull == null &&
          _documentNeedsLibrary(state.document);
      final before = state.projection;
      final materialized = _materializeRolls(state.document);
      if (materialized != state.document) {
        _apply(materialized, recordHistory: false);
      }
      refreshProjection();
      final after = state.projection;
      if (before != after || resolving) {
        ref.read(pillRollCoordinatorProvider).syncLaneProjection(arg, after);
      }
    });
    final removeGuardListener = ref
        .read(deepRoundRollGuardControllerProvider)
        .addListener(refreshProjection);
    ref.onDispose(removeGuardListener);
    final storage = ref.read(pillWorkspaceStorageProvider);
    _storage = storage;
    final restored = storage.tryLoadSync(scope);
    _hasStoredOrEditedState = restored != null;
    // 挂载即兜底物化：未锁定存档里的随机实例若缺 currentRoll 先 roll 再投影
    final document = _materializeRolls(restored ?? PillDocument.empty());
    _history = DraftHistory(document);
    final unregisterShutdown = DesktopAppShutdownService.registerStateFlush(
      flushForShutdown,
      name: 'Pill workspace ($scope)',
    );
    ref.onDispose(() {
      _disposed = true;
      unregisterShutdown();
      final group = _liveNotifiers[scope];
      group?.remove(this);
      if (group != null && group.isEmpty) {
        _liveNotifiers.remove(scope);
      }
      flushPendingPersist();
      _history.dispose();
    });
    return PillWorkspaceState(
      document: document,
      projection: _project(document),
    );
  }

  /// 用户直接编辑文本后的入口：复活无主标记、对账实例并重算投影。
  void setText(
    String text, {
    bool userEdit = false,
    bool composing = false,
    List<PromptSection>? sections,
    int? beforeCaret,
    int? caret,
  }) {
    var document = state.document;
    if (text == document.text) {
      if (userEdit && !composing) {
        _history.record(document, merge: true, caret: caret);
      }
      return;
    }
    // R02: deleting one face of a paired block removes its peers too.
    final removed = <PromptBlockInstanceBundle>[];
    int? removedMarkerIndex;
    for (final entry in document.instances.entries) {
      if (entry.value.bundleId != null && !text.contains(entry.key)) {
        removedMarkerIndex ??= document.text.indexOf(entry.key);
        removed.add(
          readPromptBlockInstanceBundleWithReader(
            ref.read,
            arg,
            entry.key,
            localDocument: document,
          ),
        );
      }
    }
    final hasPeerRemoval = removed.any(
      (bundle) => bundle.members.any((member) => member.scope != arg),
    );
    final effectiveBeforeCaret =
        beforeCaret ??
        (removedMarkerIndex != null && removedMarkerIndex >= 0
            ? (removedMarkerIndex + 1).clamp(0, document.text.length)
            : null);
    final effectiveCaret =
        caret ??
        (removedMarkerIndex != null && removedMarkerIndex >= 0
            ? removedMarkerIndex.clamp(0, text.length)
            : null);
    // Deleting a paired block during IME composition still mutates the opposite
    // face, so treat it as a shared structural transaction to keep undo atomic.
    final shouldRecordHistory = !composing || hasPeerRemoval;
    void applyChange() {
      if (effectiveBeforeCaret != null && shouldRecordHistory) {
        _history.setCurrentCaret(effectiveBeforeCaret);
      }
      document = _resurrectMarkers(document, text);
      var reconciled = PillDocumentEditor.reconcile(document, text);
      if (sections != null) {
        reconciled = reconciled.copyWith(sections: sections);
      }
      final plainTyping =
          userEdit && mapEquals(state.document.instances, reconciled.instances);
      _apply(
        reconciled,
        // Inserting/removing a marker is a structural edit, never part of the
        // adjacent typing burst. Its snapshot includes the complete instance map.
        mergeHistory: plainTyping,
        recordHistory: shouldRecordHistory,
        debouncePersist: plainTyping,
        caret: effectiveCaret,
      );
      for (final bundle in removed) {
        _removeBundlePeers(bundle);
      }
    }

    if (hasPeerRemoval) {
      ref
          .read(promptBlockTransactionCoordinatorProvider)
          .runTransaction(applyChange);
    } else {
      applyChange();
    }
  }

  /// 文本里无实例但墓碑缓存有快照的标记字符 → 恢复其实例。
  PillDocument _resurrectMarkers(PillDocument document, String text) {
    if (_tombstones.isEmpty) return document;
    final resurrected = <String, PillInstance>{};
    for (var i = 0; i < text.length; i++) {
      final codeUnit = text.codeUnitAt(i);
      if (!isPillMarkerCodeUnit(codeUnit)) continue;
      final marker = String.fromCharCode(codeUnit);
      if (document.instances.containsKey(marker) ||
          resurrected.containsKey(marker)) {
        continue;
      }
      final tomb = _tombstones.remove(marker);
      if (tomb != null) resurrected[marker] = tomb;
    }
    if (resurrected.isEmpty) return document;
    final instances = Map<String, PillInstance>.of(document.instances)
      ..addAll(resurrected);
    return document.copyWith(instances: instances);
  }

  /// 在 [offset] 处插入库块新实例。
  ///
  /// 点击插入与拖入插入共用此入口：成功插入即给块 `useCount` +1
  /// （fire-and-forget，统计失败不阻断编辑）。
  void insertBlockAt({
    required int offset,
    required String blockId,
    PillTempContent? temp,
    String prefix = '',
    bool useNegativeContent = false,
    bool countUse = true,
    String? bundleId,
    int rollScopeMask = 1,
  }) {
    final block = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blockById(blockId);
    final translationZh = block?.readingTranslationZh;
    if (temp == null && !useNegativeContent && translationZh != null) {
      insertTranslationAt(
        offset: offset,
        prefix: prefix,
        source: block!.content,
        zh: translationZh,
        marks: TranslationPill.fromJson({
          'zh': translationZh,
          'marks': block.readingTranslationMarks,
        }).marks,
        needsReview: block.readingTranslationNeedsReview,
        languageCode: block.readingTranslationLanguageCode,
        translationEdited: block.readingTranslationEdited,
        bundleId: bundleId,
        rollScopeMask: rollScopeMask,
        blockId: blockId,
      );
      if (countUse) {
        unawaited(
          ref
              .read(promptBlockLibraryNotifierProvider.notifier)
              .incrementUseCount(blockId)
              .onError((_, __) {}),
        );
      }
      return;
    }
    final safeOffset = offset.clamp(0, state.document.text.length);
    _history.setCurrentCaret(safeOffset);
    _apply(
      PillDocumentEditor.insertBlock(
        state.document,
        offset: safeOffset,
        prefix: prefix,
        blockId: blockId,
        temp: temp,
        useNegativeContent: useNegativeContent,
        bundleId: bundleId,
        rollScopeMask: rollScopeMask,
      ),
      caret: safeOffset + prefix.length + 1,
    );
    if (countUse && temp == null) {
      unawaited(
        ref
            .read(promptBlockLibraryNotifierProvider.notifier)
            .incrementUseCount(blockId)
            .onError((_, __) {}),
      );
    }
  }

  /// 在 [offset] 处以纯文本展开插入提示词，自动处理前后逗号与空格，单步入撤销历史；返回插入后的新光标位置。
  int insertPlainTextAt({
    required int offset,
    required String content,
    String? blockId,
    bool countUse = true,
  }) {
    final before = state.document;
    final ins = formatPromptTextInsertion(before.text, offset, content);
    if (ins.text.isEmpty) return offset.clamp(0, before.text.length);
    _history.setCurrentCaret(offset.clamp(0, before.text.length));
    final nextText = before.text.replaceRange(ins.start, ins.end, ins.text);
    final afterCaret = ins.start + ins.text.length;
    _apply(PillDocumentEditor.reconcile(before, nextText), caret: afterCaret);
    if (countUse && blockId != null && blockId.isNotEmpty) {
      unawaited(
        ref
            .read(promptBlockLibraryNotifierProvider.notifier)
            .incrementUseCount(blockId)
            .onError((_, __) {}),
      );
    }
    return afterCaret;
  }

  void insertTranslationAt({
    required int offset,
    required String source,
    required String zh,
    List<TranslationTagMark> marks = const [],
    bool needsReview = false,
    String languageCode = 'zh',
    bool translationEdited = false,
    String? bundleId,
    int rollScopeMask = 1,
    String blockId = '',
    bool enabled = true,
    String prefix = '',
    PillDocument? document,
  }) {
    final before = document ?? state.document;
    if (before != state.document) _history.record(before);
    final marker = PillDocumentEditor.allocateMarker(before);
    final safe = offset.clamp(0, before.text.length);
    _history.setCurrentCaret(safe);
    final instances = Map<String, PillInstance>.of(before.instances)
      ..[marker] = PillInstance(
        blockId: blockId,
        bundleId: bundleId,
        rollScopeMask: rollScopeMask,
        enabled: enabled,
        translation: TranslationPill(
          source: source,
          zh: zh,
          marks: marks,
          showOriginal: needsReview,
          needsReview: needsReview,
          languageCode: languageCode,
          translationEdited: translationEdited,
        ),
      );
    _apply(
      before.copyWith(
        text: before.text.replaceRange(safe, safe, '$prefix$marker'),
        instances: instances,
      ),
      caret: safe + prefix.length + 1,
    );
  }

  /// Apply validated inline ranges in one document write and one undo step.
  /// [afterApply] lets the binding enforce projection equality before recording
  /// history. Failed postconditions restore the document without an undo entry.
  List<String> applyInlineEdits(
    List<PillInlineEdit> edits, {
    String prefix = '',
    VoidCallback? afterApply,
    PillDocument? document,
  }) {
    final before = document ?? state.document;
    if (before != state.document) _history.record(before);
    final instances = Map<String, PillInstance>.of(before.instances);
    final markers = <String>[];
    for (final edit in edits) {
      final marker = PillDocumentEditor.allocateMarker(
        before.copyWith(instances: instances),
      );
      instances[marker] = PillInstance(
        blockId: '',
        temp: edit.temp,
        translation: edit.translation,
        enabled: edit.enabled,
      );
      markers.add(marker);
    }
    final order = List<int>.generate(edits.length, (i) => i)
      ..sort((a, b) => edits[b].start.compareTo(edits[a].start));
    var edited = before;
    for (final i in order) {
      edited = edited.copyWith(
        text: edited.text.replaceRange(
          edits[i].start,
          edits[i].end,
          '$prefix${markers[i]}',
        ),
      );
    }
    _history.closeGroup();
    _apply(
      PillDocumentEditor.reconcile(
        before.copyWith(instances: instances),
        edited.text,
      ).copyWith(sections: edited.sections),
      recordHistory: false,
    );
    try {
      afterApply?.call();
    } catch (_) {
      _apply(before, recordHistory: false);
      _tombstones.removeWhere((marker, _) => markers.contains(marker));
      rethrow;
    }
    if (_historyBatchDepth == 0) _history.record(state.document);
    return markers;
  }

  /// Split a shared occurrence without losing bundle identity on either face.
  String isolateMarkerOccurrence(String marker, {int occurrence = 0}) {
    final local = state.document.instances[marker];
    if (local == null) return marker;
    final bundle = readPromptBlockInstanceBundleWithReader(
      ref.read,
      arg,
      marker,
      localDocument: state.document,
    );
    final split = bundle.members.any(
      (member) =>
          (member.scope == arg
                  ? state.document
                  : ref.read(pillWorkspaceProvider(member.scope)).document)
              .text
              .split(member.marker)
              .length >
          2,
    );
    if (!split) return marker;
    final id = local.bundleId == null ? null : const Uuid().v4();
    var actual = marker;
    void applySplit() {
      for (final member in bundle.members) {
        final lane = member.scope == arg
            ? this
            : ref.read(pillWorkspaceProvider(member.scope).notifier);
        final (document, isolated) = PillDocumentEditor.isolateOccurrence(
          lane.state.document,
          member.marker,
          occurrence: occurrence.clamp(
            0,
            lane.state.document.text.split(member.marker).length - 2,
          ),
        );
        final instances = Map<String, PillInstance>.of(document.instances)
          ..[isolated] = document.instances[isolated]!.copyWith(bundleId: id);
        lane._apply(document.copyWith(instances: instances));
        if (member.scope == arg) actual = isolated;
      }
    }

    if (bundle.members.length > 1) {
      ref
          .read(promptBlockTransactionCoordinatorProvider)
          .runTransaction(applySplit);
    } else {
      applySplit();
    }
    return actual;
  }

  /// 文内拖动药丸：把 [marker] 的第 [occurrence] 次出现移到 [newOffset]。
  void moveMarker({
    required String marker,
    required int occurrence,
    required int newOffset,
  }) {
    _apply(
      PillDocumentEditor.moveMarker(
        state.document,
        marker: marker,
        occurrence: occurrence,
        newOffset: newOffset,
      ),
    );
  }

  /// 切换实例启用态。
  void toggleEnabled(String marker) {
    final instance = state.document.instances[marker];
    if (instance == null) return;
    _apply(
      PillDocumentEditor.setEnabled(
        state.document,
        marker,
        enabled: !instance.enabled,
      ),
    );
  }

  /// 切换实例遗传开关。
  ///
  /// 只有启用中的随机/顺序实例允许参与切换；开关本身不触发 roll，普通投影
  /// 与 roll 语义保持不变。
  void toggleEvolution(String marker) {
    final instance = state.document.instances[marker];
    if (instance == null || !instance.enabled || !instance.settings.hasRoll) {
      return;
    }
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance.copyWith(
        evolutionEnabled: !instance.evolutionEnabled,
      );
    _apply(state.document.copyWith(instances: instances));
  }

  /// 切换用户锁定：只允许锁定已有物化结果的随机/顺序实例。
  ///
  /// 锁定冻结 `currentRoll`（顺序模式同时冻结游标），不改变启用态和
  /// 触发概率；固定实例以及尚未物化的随机/顺序实例没有可锁定内容。
  void toggleLocked(String marker) {
    final instance = state.document.instances[marker];
    if (instance == null ||
        !instance.settings.hasRoll ||
        instance.currentRoll == null) {
      return;
    }
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance.copyWith(locked: !instance.locked);
    _apply(state.document.copyWith(instances: instances));
  }

  /// 更新实例随机参数（L2 弹窗确定，roll 时机 2）：写入设置；未锁定的
  /// 实例切到/更新随机或顺序模式时立即重 roll 一次（顺序模式游标从
  /// 当前位置继续取下一批），锁定实例只更新设置、内容与游标双冻结。
  void updateInstanceSettings(String marker, PillInstanceSettings settings) {
    final instance = state.document.instances[marker];
    if (instance == null) {
      AppLogger.w(
        'updateInstanceSettings: marker not found in lane "$arg", ignored',
        'PillWorkspace',
      );
      return;
    }
    var updated = instance.copyWith(settings: settings);
    if (!instance.temporary &&
        settings.hasRoll &&
        !instance.locked &&
        !_hasGuardOverride(marker, instance)) {
      final (text, nextCursor, drawn) = _rollFor(updated);
      updated = updated.copyWith(
        currentRoll: text,
        sequenceCursor: nextCursor,
        lastRollCount: drawn > 0 ? drawn : null,
      );
    }
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = updated;
    _apply(state.document.copyWith(instances: instances));
  }

  /// 双面块两侧共享的变化范围，不改变固定侧的原文内容。
  void updateInstanceRollScopeMask(String marker, int mask) {
    final instance = state.document.instances[marker];
    if (instance == null || instance.rollScopeMask == mask) return;
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance.copyWith(rollScopeMask: mask);
    _apply(state.document.copyWith(instances: instances));
  }

  /// 深度迭代：把实例的物化 roll 覆盖为外部给定文本（变异子代串）。
  ///
  /// 这是显式深度 override 入口：写 `currentRoll` → `_apply` → 投影自然
  /// 采用，不新增普通 roll 时机，也不受用户锁定过滤。仅对随机模式实例
  /// 有意义（固定模式投影不读 `currentRoll`）；marker 不存在时告警并忽略。
  void setInstanceRollOverride(String marker, String text) {
    final instance = state.document.instances[marker];
    if (instance == null) {
      AppLogger.w(
        'setInstanceRollOverride: marker not found in lane "$arg", ignored',
        'PillWorkspace',
      );
      return;
    }
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance.copyWith(currentRoll: text);
    _apply(state.document.copyWith(instances: instances));
  }

  /// 手动重 roll（L1 骰子，roll 时机 3）：顺序模式 = 走到下一批；
  /// 固定或锁定模式无操作。
  void rollMarker(String marker) {
    final instance = state.document.instances[marker];
    if (instance == null ||
        instance.temporary ||
        !instance.settings.hasRoll ||
        instance.locked ||
        _hasGuardOverride(marker, instance)) {
      return;
    }
    final (text, nextCursor, drawn) = _rollFor(instance);
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance.copyWith(
        currentRoll: text,
        sequenceCursor: nextCursor,
        lastRollCount: drawn > 0 ? drawn : null,
      );
    _apply(state.document.copyWith(instances: instances));
  }

  /// 顺序实例逐幕步进（L1 卡 ← → 箭头，FEAT-46）：一「幕」= 一个原子，
  /// 以当前批起点为基准 ±1（取模绕回），再按实例设置物化。当前批起点 =
  /// `sequenceCursor − lastRollCount`（缺键兜底 countMin），故步进精确
  /// 可逆、无需历史栈；滑窗尺寸沿用当前批的抽取数。
  /// 仅顺序模式生效；锁定/Guard 覆盖/空池一律不动。
  void stepSequence(String marker, int direction) {
    final instance = state.document.instances[marker];
    if (instance == null ||
        instance.temporary ||
        instance.settings.mode != PillRollMode.sequential ||
        instance.locked ||
        direction == 0 ||
        _hasGuardOverride(marker, instance)) {
      return;
    }
    final atoms = _resolveBlockAtoms(
      instance.blockId,
      negative: instance.useNegativeContent,
    );
    if (atoms.isEmpty) return;

    final windowSize = (instance.lastRollCount ?? instance.settings.countMin)
        .clamp(1, atoms.length);
    final batchStart = instance.sequenceCursor - windowSize;
    final newStart = (batchStart + direction.sign) % atoms.length;
    final (text, nextCursor, drawn) = PillRollEngine.rollInstanceSequential(
      settings: instance.settings,
      atoms: atoms,
      cursor: newStart,
      rng: rng,
      countOverride: windowSize,
    );
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance.copyWith(
        currentRoll: text,
        sequenceCursor: nextCursor,
        lastRollCount: drawn > 0 ? drawn : windowSize,
      );
    _apply(state.document.copyWith(instances: instances));
  }

  /// 本 lane 全部未锁定的随机/顺序实例重 roll（roll 时机 4：每次生成
  /// 入队后；顺序模式各自推进游标）。返回是否有实例的 currentRoll 或
  /// 游标发生了变化（协调器据此推送投影）。
  bool rollAllRandom() {
    var changed = false;
    final instances = Map<String, PillInstance>.of(state.document.instances);
    final enabled = state.document.sections.any((s) => !s.enabled)
        ? state.document.enabledText
        : null;
    for (final entry in instances.entries) {
      final instance = entry.value;
      if (enabled != null && !enabled.contains(entry.key)) continue;
      if (instance.temporary ||
          !instance.settings.hasRoll ||
          instance.locked ||
          _hasGuardOverride(entry.key, instance)) {
        continue;
      }
      final (rolled, nextCursor, drawn) = _rollFor(instance);
      if (rolled != instance.currentRoll ||
          nextCursor != instance.sequenceCursor) {
        instances[entry.key] = instance.copyWith(
          currentRoll: rolled,
          sequenceCursor: nextCursor,
          lastRollCount: drawn > 0 ? drawn : null,
        );
        changed = true;
      }
    }
    if (!changed) return false;
    _apply(state.document.copyWith(instances: instances));
    return true;
  }

  /// 删除标记（含未知/失效标记），文本中的出现一并清除。
  void removeMarker(String marker) {
    final bundle = readPromptBlockInstanceBundleWithReader(
      ref.read,
      arg,
      marker,
      localDocument: state.document,
    );
    final hasPeers = bundle.members.any((member) => member.scope != arg);
    void applyRemoval() {
      final idx = state.document.text.indexOf(marker);
      if (idx >= 0) {
        _history.setCurrentCaret(
          (idx + 1).clamp(0, state.document.text.length),
        );
      }
      final removed = PillDocumentEditor.removeMarker(state.document, marker);
      _apply(
        removed,
        caret: idx >= 0 ? idx.clamp(0, removed.text.length) : null,
      );
      _removeBundlePeers(bundle);
    }

    if (hasPeers) {
      ref
          .read(promptBlockTransactionCoordinatorProvider)
          .runTransaction(applyRemoval);
    } else {
      applyRemoval();
    }
  }

  void _removeBundlePeers(PromptBlockInstanceBundle bundle) {
    for (final member in bundle.members) {
      if (member.scope == arg) continue;
      final lane = pillWorkspaceProvider(member.scope);
      final peerNotifier = ref.read(lane.notifier);
      peerNotifier.removeMarker(member.marker);
      if (!peerNotifier.hasUnresolvedLibraryBlocks) {
        PillRollCoordinator.syncLaneProjectionIfPresent(
          ref,
          member.scope,
          ref.read(lane).projection,
        );
      }
    }
  }

  /// Returns the occurrence's marker (shared markers are split before editing).
  String editTempContent(
    String marker,
    String content,
    String? negativeContent, {
    int occurrence = 0,
    String editedBy = 'user',
    String? title,
    String? color,
    String? iconName,
    List<TranslationPill>? translations,
    List<TranslationPill>? negativeTranslations,
  }) {
    final local = state.document.instances[marker];
    if (local == null) return marker;
    final bundle = readPromptBlockInstanceBundleWithReader(
      ref.read,
      arg,
      marker,
      localDocument: state.document,
    );
    final block = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blockById(local.blockId);
    final existing = local.temp;
    final negativeMember = bundle.negative;
    final currentNegative = negativeMember == null
        ? block?.negativeContent
        : (negativeMember.scope == arg
                  ? this
                  : ref.read(
                      pillWorkspaceProvider(negativeMember.scope).notifier,
                    ))
              .contentForMarker(negativeMember.marker);
    final temp = PillTempContent(
      content: content,
      negativeContent:
          negativeContent ?? existing?.negativeContent ?? currentNegative,
      originalContent:
          existing?.originalContent ??
          local.translation?.source ??
          block?.content ??
          '',
      originalNegativeContent:
          existing?.originalNegativeContent ?? block?.negativeContent,
      editedAt: DateTime.now(),
      editedBy: editedBy,
      title: title ?? existing?.title,
      color: color ?? existing?.color,
      iconName: iconName ?? existing?.iconName,
      translations: PillTempContent.retainTranslations(
        content,
        translations ??
            existing?.translations ??
            (local.translation == null ? const [] : [local.translation!]),
      ),
      negativeTranslations: PillTempContent.retainTranslations(
        negativeContent ?? existing?.negativeContent ?? currentNegative ?? '',
        negativeTranslations ?? existing?.negativeTranslations ?? const [],
      ),
    );
    final split = bundle.members.any((member) {
      final document = member.scope == arg
          ? state.document
          : ref.read(pillWorkspaceProvider(member.scope)).document;
      return document.text.split(member.marker).length > 2;
    });
    final bundleId = split && local.bundleId != null
        ? const Uuid().v4()
        : local.bundleId;
    var actualMarker = marker;
    void applyTemp() {
      for (final member in bundle.members) {
        final notifier = member.scope == arg
            ? this
            : ref.read(pillWorkspaceProvider(member.scope).notifier);
        final actual = notifier._setTempOccurrence(
          member.marker,
          temp,
          occurrence.clamp(
            0,
            notifier.state.document.text.split(member.marker).length - 2,
          ),
          bundleId: bundleId,
        );
        if (member.scope == arg) actualMarker = actual;
      }
    }

    if (bundle.members.length > 1) {
      ref
          .read(promptBlockTransactionCoordinatorProvider)
          .runTransaction(applyTemp);
    } else {
      applyTemp();
    }
    _syncBundle(bundle);
    return actualMarker;
  }

  String _setTempOccurrence(
    String marker,
    PillTempContent temp,
    int occurrence, {
    String? bundleId,
  }) {
    final (document, actual) = PillDocumentEditor.isolateOccurrence(
      state.document,
      marker,
      occurrence: occurrence,
    );
    final instance = document.instances[actual]!;
    final instances = Map<String, PillInstance>.of(document.instances)
      ..[actual] = instance.copyWith(temp: temp, bundleId: bundleId);
    _apply(document.copyWith(instances: instances));
    return actual;
  }

  void _syncBundle(PromptBlockInstanceBundle bundle) {
    for (final member in bundle.members) {
      final notifier = member.scope == arg
          ? this
          : ref.read(pillWorkspaceProvider(member.scope).notifier);
      if (notifier.hasUnresolvedLibraryBlocks) continue;
      final projection = member.scope == arg
          ? state.projection
          : ref.read(pillWorkspaceProvider(member.scope)).projection;
      PillRollCoordinator.syncLaneProjectionIfPresent(
        ref,
        member.scope,
        projection,
      );
    }
  }

  void revertTemp(String marker) {
    final local = state.document.instances[marker];
    // A library-free temp has no original definition to restore.
    if (local?.blockId == '' && local?.temporary == true) return;
    final bundle = readPromptBlockInstanceBundleWithReader(
      ref.read,
      arg,
      marker,
      localDocument: state.document,
    );
    void applyRevert() {
      for (final member in bundle.members) {
        final notifier = member.scope == arg
            ? this
            : ref.read(pillWorkspaceProvider(member.scope).notifier);
        notifier._replaceTemp(member.marker);
      }
    }

    if (bundle.members.length > 1) {
      ref
          .read(promptBlockTransactionCoordinatorProvider)
          .runTransaction(applyRevert);
    } else {
      applyRevert();
    }
    _syncBundle(bundle);
  }

  void _replaceTemp(String marker, {String? blockId}) {
    final instance = state.document.instances[marker];
    if (instance?.temp == null) return;
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = instance!.copyWith(
        temp: null,
        blockId: blockId,
        clearTranslation: blockId != null,
        settings: blockId == null
            ? instance.settings
            : PillInstanceSettings.fixedDefault,
      );
    _apply(state.document.copyWith(instances: instances));
  }

  Future<PromptBlock?> saveTempAsNewBlock(
    String marker, {
    int? occurrence,
    String? title,
    String? folderId,
    String? color,
    String? iconName,
    VoidCallback? beforeWrite,
  }) async {
    final local = state.document.instances[marker];
    final temp = local?.temp;
    if (temp == null) return null;
    final actualTitle = title ?? temp.title;
    if (actualTitle == null || actualTitle.trim().isEmpty) {
      throw ArgumentError.value(
        actualTitle,
        'title',
        'A block title is required',
      );
    }
    final bundle = readPromptBlockInstanceBundleWithReader(
      ref.read,
      arg,
      marker,
      localDocument: state.document,
    );
    final original = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blockById(local!.blockId);
    final originalTexts = {
      if (occurrence != null)
        for (final member in bundle.members)
          member.scope:
              (member.scope == arg
                      ? state.document
                      : ref.read(pillWorkspaceProvider(member.scope)).document)
                  .text,
    };
    final created = await ref
        .read(promptBlockLibraryNotifierProvider.notifier)
        .createBlock(
          title: actualTitle,
          folderId: folderId,
          content: temp.content,
          readingTranslationZh: temp.reading,
          readingTranslationNeedsReview: temp.translations.any(
            (t) => t.needsReview,
          ),
          readingTranslationLanguageCode:
              temp.translations.firstOrNull?.languageCode ?? 'zh',
          readingTranslationEdited: temp.translations.isNotEmpty,
          negativeContent: temp.negativeContent ?? '',
          color: color ?? original?.color ?? temp.color ?? '#FF607D8B',
          appearance: original?.appearance ?? 'classic',
          iconName: iconName ?? original?.iconName ?? temp.iconName,
          tags: original?.tags ?? const [],
          generationSettings: original?.generationSettings,
          beforeWrite: beforeWrite,
        );
    // Never overwrite a newer occurrence edit while the library was saving.
    final unchanged = bundle.members.every(
      (member) =>
          (member.scope == arg
                  ? state.document
                  : ref.read(pillWorkspaceProvider(member.scope)).document)
              .instances[member.marker] ==
          member.instance,
    );
    if (unchanged &&
        originalTexts.entries.every(
          (entry) =>
              (entry.key == arg
                      ? state.document
                      : ref.read(pillWorkspaceProvider(entry.key)).document)
                  .text ==
              entry.value,
        )) {
      // Split only after admission. A failed write must leave both lanes intact.
      // Keep splitting + replacing in one shared transaction and one history
      // step per lane so a single Ctrl+Z reverts both faces cleanly.
      late PromptBlockInstanceBundle selected;
      final lanes = <PillWorkspaceNotifier>[
        for (final member in bundle.members)
          member.scope == arg
              ? this
              : ref.read(pillWorkspaceProvider(member.scope).notifier),
      ];
      void applyBatched(int index) {
        if (index >= lanes.length) {
          selected = occurrence == null
              ? bundle
              : readPromptBlockInstanceBundleWithReader(
                  ref.read,
                  arg,
                  isolateMarkerOccurrence(marker, occurrence: occurrence),
                  localDocument: state.document,
                );
          for (final member in selected.members) {
            final notifier = member.scope == arg
                ? this
                : ref.read(pillWorkspaceProvider(member.scope).notifier);
            notifier._replaceTemp(member.marker, blockId: created.id);
          }
          return;
        }
        lanes[index].editAsSingleStep(() => applyBatched(index + 1));
      }

      if (bundle.members.length > 1) {
        ref
            .read(promptBlockTransactionCoordinatorProvider)
            .runTransaction(() => applyBatched(0));
      } else {
        applyBatched(0);
      }
      _syncBundle(selected);
    }
    return created;
  }

  /// Current fixed/rolled source even when disabled; useful when editing only
  /// the other side of a bundle without changing this side's content.
  String contentForMarker(String marker) {
    final instance = state.document.instances[marker];
    if (instance == null) return '';
    return _resolveMarkerInstance(marker, instance) ?? '';
  }

  String projectionForMarker(String marker) =>
      PillDocumentEditor.projectWithMarker(
        state.document.copyWith(text: marker),
        _resolveMarkerInstance,
      );

  /// Explicit expansion does not trigger bundle deletion during reconciliation.
  void expandMarker(
    String marker, {
    int occurrence = 0,
    String? tempContent,
    String? tempNegativeContent,
  }) {
    final bundle = readPromptBlockInstanceBundleWithReader(
      ref.read,
      arg,
      marker,
      localDocument: state.document,
    );
    void applyExpand() {
      for (final member in bundle.members) {
        final notifier = member.scope == arg
            ? this
            : ref.read(pillWorkspaceProvider(member.scope).notifier);
        notifier._expandOccurrence(
          member.marker,
          occurrence.clamp(
            0,
            notifier.state.document.text.split(member.marker).length - 2,
          ),
          content: member.instance.useNegativeContent
              ? tempNegativeContent
              : tempContent,
        );
      }
    }

    if (bundle.members.length > 1) {
      ref
          .read(promptBlockTransactionCoordinatorProvider)
          .runTransaction(applyExpand);
    } else {
      applyExpand();
    }
    _syncBundle(bundle);
  }

  void _expandOccurrence(String marker, int occurrence, {String? content}) {
    _apply(
      PillDocumentEditor.expandOccurrence(
        state.document,
        marker,
        occurrence: occurrence,
        resolveMarker: _resolveMarkerInstance,
        temporaryContent: content,
      ),
    );
  }

  void updateTranslation(String marker, TranslationPill translation) {
    final before = state.document.instances[marker];
    if (before?.translation == null) return;
    final instances = Map<String, PillInstance>.of(state.document.instances)
      ..[marker] = before!.copyWith(translation: translation);
    _apply(state.document.copyWith(instances: instances));
  }

  void unwrapTranslation(String marker, {required String source}) {
    final before = state.document;
    final after = PillDocumentEditor.unwrapTranslation(
      before,
      marker,
      source: source,
    );
    if (after != before) _apply(after);
  }

  int unwrapAllTranslations() {
    final before = state.document;
    final count = before.instances.values
        .where((instance) => instance.translation != null)
        .length;
    if (count == 0) return 0;
    _apply(PillDocumentEditor.unwrapAllTranslations(before));
    _tombstones.removeWhere((_, instance) => instance.translation != null);
    return count;
  }

  /// Replace one complete, unchanged document snapshot with translation pills.
  /// A caller may retain the previous document for a one-step undo.
  bool replaceIfCurrent(PillDocument expected, PillDocument replacement) {
    if (state.document != expected) return false;
    _apply(replacement);
    return true;
  }

  void showAllTranslations({required bool original}) {
    final instances = Map<String, PillInstance>.of(state.document.instances);
    var changed = false;
    for (final entry in instances.entries) {
      final translation = entry.value.translation;
      if (translation == null || translation.showOriginal == original) continue;
      instances[entry.key] = entry.value.copyWith(
        translation: translation.copyWith(showOriginal: original),
      );
      changed = true;
    }
    if (changed) _apply(state.document.copyWith(instances: instances));
  }

  /// 用外部纯文本整体重建（剥离任何私有区字符，实例清空）。
  void replaceWithPlainText(String text, {bool fromExternalSync = false}) {
    _apply(
      PillDocument(
        text: PillDocumentEditor.stripMarkers(text),
        instances: const {},
      ),
      fromExternalSync: fromExternalSync,
    );
  }

  /// Whether this lane is a pristine empty lane eligible for one-time plain
  /// text seeding (never previously persisted, edited, or cleared).
  bool get canSeedFromPlainText {
    if (_hasStoredOrEditedState ||
        _pendingProjectionSyncToken != null ||
        _history.canUndo ||
        _history.canRedo) {
      return false;
    }
    final current = state.document;
    return current.sections.isEmpty &&
        current.text.isEmpty &&
        current.instances.isEmpty &&
        current.readings.isEmpty;
  }

  /// Whether the current document contains enabled library-backed markers that
  /// cannot resolve yet because the block library has not finished loading.
  bool get hasUnresolvedLibraryBlocks {
    if (ref.read(promptBlockLibraryNotifierProvider).valueOrNull != null) {
      return false;
    }
    return _documentNeedsLibrary(state.document);
  }

  static bool _documentNeedsLibrary(PillDocument document) {
    for (final entry in document.instances.entries) {
      final instance = entry.value;
      if (!instance.enabled ||
          instance.temporary ||
          instance.translation != null) {
        continue;
      }
      if (instance.settings.hasRoll && instance.currentRoll != null) {
        continue;
      }
      if (document.text.contains(entry.key)) {
        return true;
      }
    }
    return false;
  }

  /// 首次打开空 lane 时的存量播种：若已有存档、历史或编辑（含未投递清空）绝不覆盖。
  bool seedFromPlainText(String text) {
    if (text.isEmpty || !canSeedFromPlainText) {
      return false;
    }
    replaceWithPlainText(text, fromExternalSync: true);
    return true;
  }

  /// 外部纯文本写入的统一协调入口（与旧工作区语义一致）：
  /// 与当前投影等价时保留文档结构，否则重建。返回是否发生了重建。
  bool syncFromPlainText(String text) {
    if (state.projection == text) {
      _pendingProjectionSyncToken = null;
      return false;
    }
    replaceWithPlainText(text, fromExternalSync: true);
    return true;
  }

  /// 用完整文档快照整体恢复（Recipe 载入等外部场景）。
  ///
  /// 与 [build] 恢复同一路径：`_apply` 内部为未锁定实例兜底物化缺失的
  /// currentRoll（不新增 roll 时机）、记录墓碑并重算投影、分键持久化。
  void restoreDocument(PillDocument document) {
    _apply(document);
  }

  /// 块库内容变化后由编辑器调用：投影可能已变，需要重新发出。
  void refreshProjection() {
    final projection = _project(state.document);
    if (projection != state.projection) {
      state = state.copyWith(projection: projection);
    }
  }

  /// 当前 marker 的有效随机 roll。Guard 覆盖只存在于投影层，文档里的
  /// `currentRoll` 保持为进入深度轮前的真实值。
  String? effectiveRollFor(String marker) {
    final instance = state.document.instances[marker];
    if (instance == null || !instance.settings.hasRoll) return null;
    return _effectiveRollFor(marker, instance);
  }

  String? _effectiveRollFor(String marker, PillInstance instance) {
    return ref
        .read(deepRoundRollGuardControllerProvider)
        .effectiveRoll(arg, marker, instance);
  }

  void setFolded(String? id, bool collapsed) {
    final doc = state.document;
    final next = doc.copyWith(
      sections: [
        for (final s in doc.sections)
          id == null || s.id == id ? s.copyWith(collapsed: collapsed) : s,
      ],
    );
    if (doc == next) return;
    _history.updateCurrent(next);
    _apply(next, recordHistory: false);
  }

  String _project(PillDocument document) {
    return PillDocumentEditor.project(
      document,
      _resolveInstance,
      resolveMarker: _resolveMarkerInstance,
    );
  }

  /// 实例内容解析（P2.5）：固定模式 = 块库实时内容；随机/顺序模式 =
  /// 物化的 `currentRoll`（投影永不 roll，物化只在文档变更点发生）。
  String? _resolveInstance(PillInstance instance) {
    if (instance.temporary) return instance.tempProjection;
    if (instance.translation case final translation?) return translation.source;
    if (instance.settings.hasRoll) return instance.currentRoll;
    return _resolveBlockContent(instance);
  }

  String? _resolveMarkerInstance(String marker, PillInstance instance) {
    if (instance.temporary) return instance.tempProjection;
    if (instance.translation case final translation?) return translation.source;
    if (instance.settings.hasRoll) return _effectiveRollFor(marker, instance);
    return _resolveBlockContent(instance);
  }

  bool _hasGuardOverride(String marker, PillInstance instance) {
    return ref
        .read(deepRoundRollGuardControllerProvider)
        .hasOverride(arg, marker, instance: instance);
  }

  String? _resolveBlockContent(PillInstance instance) {
    final block = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blockById(instance.blockId);
    return instance.useNegativeContent
        ? block?.negativeContent
        : block?.content;
  }

  /// 抽取用原子集合（FEAT-79）：显式 atoms 优先，否则顶层逗号切分。
  List<String> _resolveBlockAtoms(String blockId, {bool negative = false}) {
    final block = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blockById(blockId);
    return negative
        ? block?.negativeAtomsOrSplit ?? const []
        : block?.atomsOrSplit ?? const [];
  }

  /// 未锁定随机/顺序实例的兜底物化：`currentRoll == null` 时立即 roll 一次
  /// （顺序模式从当前游标取第一批并推进）。锁定实例保留缺失值，避免普通
  /// 更新路径绕过用户锁定。保证「L1 显示 = 生成发送 = token 计数」三者
  /// 永远同一份。
  PillDocument _materializeRolls(PillDocument document) {
    if (ref.read(promptBlockLibraryNotifierProvider).valueOrNull == null) {
      return document;
    }
    var changed = false;
    final instances = Map<String, PillInstance>.of(document.instances);
    for (final entry in instances.entries) {
      final instance = entry.value;
      if (!instance.temporary &&
          instance.settings.hasRoll &&
          !instance.locked &&
          instance.currentRoll == null &&
          !_hasGuardOverride(entry.key, instance)) {
        final (text, nextCursor, drawn) = _rollFor(instance);
        instances[entry.key] = instance.copyWith(
          currentRoll: text,
          sequenceCursor: nextCursor,
          lastRollCount: drawn > 0 ? drawn : null,
        );
        changed = true;
      }
    }
    return changed ? document.copyWith(instances: instances) : document;
  }

  /// 对单个实例执行 roll：块内容切原子 → 随机引擎。顺序模式走
  /// [PillRollEngine.rollInstanceSequential]（游标入出参 + 实际抽取数
  /// 供 `lastRollCount` 记账），其余模式游标与计数原样带回（固定/随机
  /// 实例不读这两个值）。
  (String, int, int) _rollFor(PillInstance instance) {
    final atoms = _resolveBlockAtoms(
      instance.blockId,
      negative: instance.useNegativeContent,
    );
    if (instance.settings.mode == PillRollMode.sequential) {
      return PillRollEngine.rollInstanceSequential(
        settings: instance.settings,
        atoms: atoms,
        cursor: instance.sequenceCursor,
        rng: rng,
      );
    }
    return (
      PillRollEngine.rollInstance(
        settings: instance.settings,
        atoms: atoms,
        rng: rng,
      ),
      instance.sequenceCursor,
      0,
    );
  }

  void _apply(
    PillDocument document, {
    bool mergeHistory = false,
    bool recordHistory = true,
    bool debouncePersist = false,
    bool fromExternalSync = false,
    int? caret,
  }) {
    activeScopes.add(arg);
    _hasStoredOrEditedState = true;
    document = _materializeRolls(document);
    final activeTxId = _activeTransactionId;
    if (_historyBatchDepth > 0 && activeTxId != null) {
      _batchTransactionId ??= activeTxId;
    }
    if (recordHistory && _historyBatchDepth == 0) {
      _history.record(
        document,
        merge: mergeHistory,
        transactionId: activeTxId,
        caret: caret,
      );
    }
    _recordTombstones(state.document, document);
    final nextProjection = _project(document);
    final projectionChanged = nextProjection != state.projection;
    state = PillWorkspaceState(document: document, projection: nextProjection);
    if (fromExternalSync) {
      _pendingProjectionSyncToken = null;
      _needsCharacterFlush = false;
    } else if (projectionChanged) {
      _pendingProjectionSyncToken = ++_projectionSyncCounter;
      if (arg.startsWith('char:')) {
        _needsCharacterFlush = true;
      }
    }
    ref.read(pillWorkspaceRevisionProvider.notifier).state++;
    if (debouncePersist) {
      _schedulePersist(document);
    } else {
      unawaited(_persistNow(document));
    }
  }

  /// 新旧文档间消失的实例进墓碑缓存（供剪切-粘贴复活）。
  void _recordTombstones(PillDocument before, PillDocument after) {
    if (before.instances.isEmpty) return;
    for (final entry in before.instances.entries) {
      if (!after.instances.containsKey(entry.key)) {
        _tombstones[entry.key] = entry.value;
      }
    }
    while (_tombstones.length > _tombstoneCapacity) {
      _tombstones.remove(_tombstones.keys.first);
    }
  }

  void _schedulePersist(PillDocument document) {
    _pendingPersistDocument = document;
    _pendingPersistGeneration = _storage.scopeGeneration(arg);
    _persistTimer?.cancel();
    _persistTimer = Timer(_typingPersistDebounce, () {
      _persistTimer = null;
      final pending = _pendingPersistDocument;
      final expectedGen = _pendingPersistGeneration;
      _pendingPersistDocument = null;
      _pendingPersistGeneration = null;
      if (pending != null) {
        unawaited(_persistNow(pending, expectedGeneration: expectedGen));
      }
    });
  }

  Future<void> _persistNow(PillDocument document, {int? expectedGeneration}) {
    _persistTimer?.cancel();
    _persistTimer = null;
    _pendingPersistDocument = null;
    _pendingPersistGeneration = null;
    // 持久化失败不打断编辑，Box 未打开时内部直接跳过。
    return _storage.persist(
      arg,
      document,
      expectedGeneration: expectedGeneration,
    );
  }
}

/// 按 scope 取药丸工作区（同参返回同一 provider 实例，家族内隔离）。
final pillWorkspaceProvider =
    NotifierProvider.family<PillWorkspaceNotifier, PillWorkspaceState, String>(
      PillWorkspaceNotifier.new,
    );

/// 主提示词（正向）lane 的便捷别名，等价 `pillWorkspaceProvider('main')`。
final pillWorkspaceNotifierProvider = pillWorkspaceProvider(PillScopes.main);
