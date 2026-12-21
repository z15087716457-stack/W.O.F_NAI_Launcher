import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/external_session.dart';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/nai_agent/pi_host_client.dart';
import '../../../core/nai_agent/attachment_image.dart';
import '../../../core/nai_agent/vision_access.dart';
import 'nai_agent_settings_binding.dart' show refreshNaiAgentRuntimeSettings;
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';

typedef AgentClientFactory =
    Future<PiHostClient> Function(
      AgentWorkspace workspace,
      AgentChat chat,
      AgentSettings settings,
      String systemPrompt,
      File? resume,
    );

enum AgentStreamPhase { thinking, writing }

/// Live projections and UI drafts only. Official Pi owns messages and execution.
class AgentChatRuntime {
  AgentChatRuntime(this.workspace, this.chat, AgentComposerState composer)
    : _composer = composer;
  final AgentWorkspace workspace;
  AgentChat chat;
  AgentComposerState _composer;
  int _composerRevision = 0;
  AgentComposerState get composer => _composer;
  set composer(AgentComposerState value) {
    if (value.text != _composer.text ||
        !listEquals(value.attachments, _composer.attachments)) {
      _composerRevision++;
    }
    _composer = value;
  }

  void _setComposerText(String text) {
    composer = AgentComposerState(
      text: text,
      attachments: composer.attachments,
      pending: composer.pending,
      interrupted: composer.interrupted,
    );
  }

  PiHostClient? client;
  ExternalAgentSession? external;
  final Map<String, NaiAgentCancellation> externalCalls = {};
  Future<void> Function()? disconnectExternal;
  StreamSubscription<Map<String, dynamic>>? subscription;
  List<Map<String, dynamic>> messages = [], queue = [];
  List<Map<String, dynamic>> historyMessages = [];
  int historyOffset = 0, historyUserOffset = 0;
  String? historyCursor;
  bool loadingEarlierHistory = false;
  bool loadingHistoryIndex = false;
  String? historyVersion, _historyIndexVersion;
  List<Map<String, dynamic>> historyIndex = const [];
  _HistoryPosition? _recentHistory;
  _HistoryPage? _focusedHistory;
  bool _readingHistory = false;
  int _historyBranchRevision = 0;

  bool get detachedHistory => _focusedHistory != null;
  int get displayHistoryOffset =>
      _focusedHistory?.start.offset ?? historyOffset;
  int get displayHistoryUserOffset =>
      _focusedHistory?.start.userOffset ?? historyUserOffset;
  String? get displayHistoryCursor =>
      _focusedHistory == null ? historyCursor : _focusedHistory!.start.cursor;
  List<Map<String, dynamic>> get displayEntries =>
      _focusedHistory?.entries ?? entries;

  // Tool calls can finish in the same millisecond.
  static Object _messageKey(Map<String, dynamic> message) =>
      (message['role'], message['timestamp'], message['toolCallId']);

  List<Map<String, dynamic>>? _cachedDisplayMessages;
  List<Map<String, dynamic>>? _cachedDisplayHistory;
  List<Map<String, dynamic>>? _cachedDisplayLive;
  int _cachedDisplayHistoryLen = -1;
  int _cachedDisplayLiveLen = -1;
  Map<String, dynamic>? _cachedDisplayLiveLast;

  /// Loaded current-branch display, with live updates replacing persisted copies.
  /// This never changes the compacted messages sent to Pi/model providers.
  List<Map<String, dynamic>> get displayMessages {
    if (external case final value?) {
      return value.displayMessages(chat.createdAt);
    }
    if (_focusedHistory case final page?) return page.messages;
    if (historyMessages.isEmpty) return messages;
    final cached = _cachedDisplayMessages;
    if (cached != null &&
        identical(_cachedDisplayHistory, historyMessages) &&
        _cachedDisplayHistoryLen == historyMessages.length &&
        identical(_cachedDisplayLive, messages) &&
        _cachedDisplayLiveLen == messages.length &&
        (messages.isEmpty ||
            identical(_cachedDisplayLiveLast, messages.last))) {
      return cached;
    }
    final live = {
      for (final message in messages) _messageKey(message): message,
    };
    final saved = {for (final message in historyMessages) _messageKey(message)};
    final combined = [
      for (final message in historyMessages)
        live[_messageKey(message)] ?? message,
      for (final message in messages)
        if (!saved.contains(_messageKey(message))) message,
    ];
    _cachedDisplayMessages = combined;
    _cachedDisplayHistory = historyMessages;
    _cachedDisplayHistoryLen = historyMessages.length;
    _cachedDisplayLive = messages;
    _cachedDisplayLiveLen = messages.length;
    _cachedDisplayLiveLast = messages.isEmpty ? null : messages.last;
    return combined;
  }

  Map<String, dynamic> stats = {}, context = {}, cacheWarming = {};
  List<Map<String, dynamic>> entries = [], userEntries = [], commands = [];
  final Map<String, Map<String, dynamic>> tools = {};
  final Map<String, String> extensionStatus = {};
  final Map<String, List<String>> extensionWidgets = {};
  final List<String> extensionNotices = [];
  final autoCompactions = <String>{};
  String? suggestion;
  int suggestionTurn = -1;
  bool suggestionAllowed = false;
  int _suggestionRevision = 0;
  int _suggestionCancels = 0;
  String? compactionReason;
  bool compacting = false;
  static String compactionKey(Map message) =>
      jsonEncode([message['summary'], message['tokensBefore']]);
  String? visionNotice;
  int _visionNoticeRevision = 0;
  void _clearVisionNotice() {
    visionNotice = null;
    _visionNoticeRevision++;
  }

  bool _running = false;
  bool get running => _running;
  set running(bool value) {
    if (value && !_running) {
      streamPhase = AgentStreamPhase.thinking;
      executingTools.clear();
    }
    if (!value) {
      retryProgress = null;
      _pendingAssistantError = null;
    }
    _running = value;
  }

  bool starting = false, waitingForSlot = false;
  ({int attempt, int limit, int? waitId})? retryProgress;
  bool get retrying => retryProgress != null;
  Map<String, dynamic>? _pendingAssistantError;
  AgentStreamPhase streamPhase = AgentStreamPhase.thinking;
  final Map<String, Map<String, dynamic>> executingTools = {};

  /// Tracks Pi auto-retry progress and wait handles across all sidebar runtimes.
  void recordRetryEvent(Map event) {
    switch (event['type']) {
      case 'auto_retry_start':
        final progress = (
          attempt: event['attempt'] as int? ?? 0,
          limit: event['maxAttempts'] as int? ?? 0,
          waitId: event['retryId'] as int?,
        );
        retryProgress = progress;
        _pendingAssistantError = null;
        AppLogger.w(
          'Agent retry attempt=${progress.attempt} limit=${progress.limit} '
              'delayMs=${event['delayMs'] as int?}',
          'NETWORK',
        );
      case 'retry_wait_end':
        final p = retryProgress;
        if (p != null && p.waitId == event['retryId']) {
          retryProgress = (attempt: p.attempt, limit: p.limit, waitId: null);
        }
      case 'auto_retry_end':
        retryProgress = null;
        AppLogger.w(
          'Agent retry finished attempt=${event['attempt'] as int?} '
              'success=${event['success'] == true}',
          'NETWORK',
        );
      case 'agent_settled':
        retryProgress = null;
      case 'tool_execution_start':
        retryProgress = null;
      case 'message_update':
        final delta = event['assistantMessageEvent'] as Map?;
        if (const {
          'thinking_delta',
          'text_delta',
          'toolcall_delta',
        }.contains(delta?['type'])) {
          retryProgress = null;
        }
    }
  }

  /// Activity is transient, separate from the completed tool history in tools.
  /// The controller publishes it with the existing event notification cadence.
  void recordActivityEvent(Map<String, dynamic> envelope) {
    if (envelope['type'] == 'request_started') {
      streamPhase = AgentStreamPhase.thinking;
    }
    final event = envelope['event'];
    if (event is! Map) return;
    switch (event['type']) {
      case 'message_start':
        if ((event['message'] as Map?)?['role'] == 'assistant') {
          streamPhase = AgentStreamPhase.thinking;
        }
      case 'message_update':
        final delta = event['assistantMessageEvent'] as Map?;
        switch (delta?['type']) {
          case 'text_delta':
            streamPhase = AgentStreamPhase.writing;
          case 'thinking_delta' || 'toolcall_delta':
            streamPhase = AgentStreamPhase.thinking;
        }
      case 'tool_execution_start':
        executingTools[event['toolCallId'] as String] = Map.from(event);
      case 'tool_execution_update':
        final id = event['toolCallId'] as String;
        if (executingTools.containsKey(id)) {
          executingTools[id] = {
            ...executingTools[id]!,
            ...Map<String, dynamic>.from(event),
          };
        }
      case 'tool_execution_end':
        executingTools.remove(event['toolCallId']);
        streamPhase = AgentStreamPhase.thinking;
    }
  }

  Future<void>? _starting, _closingHost;
  String? error, providerId, modelId, reasoningEffort;
  int usageRevision = 0;
  int importingImages = 0;
  int pendingImageCount = 0;
  int pendingSends = 0;
  bool _resending = false;
  int modelRevision = -1;
  int uiRevision = 0;
  int? maxRequestsPerRun;
  int? runLimitHit;
  String? extensionSignature;
  String mcpStatus = '';
  String? localAction;
  int localActionRevision = 0;

  static Map _entryMessage(Map entry) =>
      entry['message'] is Map ? entry['message'] as Map : entry;

  Map<Object, String>? _cachedUserEntryIds;
  List<Map<String, dynamic>>? _cachedUserEntryDisplay;
  List<Map<String, dynamic>>? _cachedUserEntryFork;
  int _cachedUserEntryDisplayLen = -1;
  int _cachedUserEntryForkLen = -1;

  /// Host entries are flat and current-branch only. Older snapshots were nested.
  /// userEntries is an all-branches fork menu, not a source of branch membership.
  Map<Object, String> get userEntryIdsByTimestamp {
    final currentEntries = displayEntries;
    final cached = _cachedUserEntryIds;
    if (cached != null &&
        identical(_cachedUserEntryDisplay, currentEntries) &&
        _cachedUserEntryDisplayLen == currentEntries.length &&
        identical(_cachedUserEntryFork, userEntries) &&
        _cachedUserEntryForkLen == userEntries.length) {
      return cached;
    }
    final ids = <Object, String>{};
    for (final entry in currentEntries.followedBy(userEntries)) {
      final value = _entryMessage(entry);
      final timestamp = value['timestamp'];
      final id = entry['id'] ?? entry['entryId'];
      if (value['role'] == 'user' && timestamp != null && id is String) {
        ids.putIfAbsent(timestamp, () => id);
      }
    }
    _cachedUserEntryIds = ids;
    _cachedUserEntryDisplay = currentEntries;
    _cachedUserEntryDisplayLen = currentEntries.length;
    _cachedUserEntryFork = userEntries;
    _cachedUserEntryForkLen = userEntries.length;
    return ids;
  }

  /// Resolve only a user entry on the current branch, never the fork menu.
  Map<String, dynamic>? userMessageForEntry(String entryId) {
    final entry = displayEntries.where((e) => e['id'] == entryId).firstOrNull;
    if (entry == null) return null;
    final value = _entryMessage(entry);
    if (value['role'] != 'user' || value['timestamp'] == null) return null;
    return displayMessages
        .where(
          (m) => m['role'] == 'user' && m['timestamp'] == value['timestamp'],
        )
        .firstOrNull;
  }
}

typedef _HistoryPosition = ({int offset, int userOffset, String? cursor});
typedef _HistoryPage = ({
  _HistoryPosition start,
  List<Map<String, dynamic>> messages,
  List<Map<String, dynamic>> entries,
});

class NaiAgentWorkspaceController extends ChangeNotifier {
  NaiAgentWorkspaceController({
    required this.store,
    required this.startClient,
    required this.initialWorkspaceName,
    required this.initialChatName,
    this.createMeter,
    int Function()? readModelRevision,
    this.hostIdleTimeout = const Duration(minutes: 30),
  }) : readModelRevision = readModelRevision ?? (() => 0);
  final AgentWorkspaceStore store;
  final AgentClientFactory startClient;
  final void Function(Map<String, dynamic>) Function()? createMeter;
  final String initialWorkspaceName, initialChatName;
  final int Function() readModelRevision;
  final Duration hostIdleTimeout;
  Future<void> ready = Future.value();
  String? initializationError;
  AgentSettings settings = const AgentSettings();
  List<AgentWorkspace> workspaces = [];
  List<AgentChat> chats = [];
  final Map<String, AgentChatRuntime> _runtimes = {};
  final Set<AgentChatRuntime> _discardedDrafts = {};
  final Set<String> _deletingChats = {}, _deletingWorkspaces = {};
  AgentWorkspace? selectedWorkspace;
  AgentChatRuntime? selected;
  bool initialized = false, _disposed = false;
  Future<void>? _closeFuture;
  Timer? _streamNotification, _idleHostTimer;
  static const Duration composerPersistDebounce = Duration(milliseconds: 300);
  final Map<String, Timer> _composerPersistTimers = {};
  int _selectionRevision = 0;

  void _cancelComposerPersistTimer(String chatId) {
    _composerPersistTimers.remove(chatId)?.cancel();
  }

  Future<void> flushComposerPersist([AgentChatRuntime? target]) async {
    if (target != null) {
      final timer = _composerPersistTimers.remove(target.chat.id);
      if (timer == null) return;
      timer.cancel();
      await _persist(target);
      return;
    }
    if (_composerPersistTimers.isEmpty) return;
    final pendingIds = _composerPersistTimers.keys.toList();
    for (final id in pendingIds) {
      _composerPersistTimers.remove(id)?.cancel();
    }
    await Future.wait([
      for (final id in pendingIds)
        if (_runtimes[id] case final runtime?) _persist(runtime),
    ]);
  }

  /// Read-only inventory for sidebar chat status; never creates a runtime.
  Iterable<AgentChatRuntime> get heldRuntimes => _runtimes.values;
  Iterable<AgentChatRuntime> get runningChats =>
      _runtimes.values.where((chat) => chat.running);

  AgentChatRuntime? get latestUnreadExternal {
    AgentChatRuntime? latest;
    for (final runtime in _runtimes.values) {
      if (runtime.external?.unread != true) continue;
      if (latest == null ||
          runtime.external!.unreadAt > latest.external!.unreadAt) {
        latest = runtime;
      }
    }
    return latest;
  }

  void externalResult(AgentChatRuntime runtime, ExternalAgentCall call) {
    final result = call.result!;
    final details = result['details'] as Map?;
    final session = runtime.external!;
    if (details?['code'] == 'cancelled' ||
        details?['status'] == 'cancelled' ||
        details?['cancelled'] == true) {
      session.unread = session.notice != null;
      if (session.notice != null) {
        session.unreadAt = session.notice!.at.millisecondsSinceEpoch;
      }
      return;
    }
    session.unread = selected != runtime || !settings.panelExpanded;
    session.unreadAt = call.finishedAt!;
    session.notice = session.unread
        ? ExternalAgentNotice(
            id: call.id,
            at: DateTime.fromMillisecondsSinceEpoch(call.finishedAt!),
            isError: result['isError'] == true || details?['ok'] == false,
            title: call.name == 'prompt_set'
                ? (details?['title'] as String?)
                : null,
          )
        : null;
  }

  /// External sessions never create a Pi host or replace the current composer.
  Future<AgentChatRuntime> openExternal({
    ExternalProject? project,
    required String workspaceId,
    required String client,
    String? sessionId,
    String summary = '',
  }) async {
    await ready;
    final workspace = project == studioTarget && sessionId == null
        ? await store.studioWorkspace()
        : await store.getWorkspace(workspaceId);
    if (!workspaces.any((w) => w.id == workspace.id)) {
      workspaces = [...workspaces, workspace];
    }
    final AgentChat chat;
    if (sessionId == null) {
      chat = await store.createChat(
        workspaceId,
        summary.trim().isEmpty ? client : summary.trim().split('\n').first,
        externalClient: client,
      );
    } else {
      chat = (await store.listChats(workspaceId)).firstWhere(
        (c) => c.id == sessionId && c.externalClient == client,
        orElse: () => throw const NaiAgentToolError(
          'session_missing',
          'External session does not belong to this workspace/client',
        ),
      );
    }
    final runtime = _runtimes[chat.id] ??= AgentChatRuntime(
      workspace,
      chat,
      const AgentComposerState(),
    );
    runtime.external ??= sessionId == null
        ? ExternalAgentSession(project: project)
        : ExternalAgentSession.fromJson(
            await store.readExternalChat(workspaceId, chat.id),
          );
    if (runtime.external!.project != project) {
      throw const NaiAgentToolError(
        'target_changed',
        'Use a separate session for each project or book',
      );
    }
    if (runtime.external!.summary.isEmpty) runtime.external!.summary = summary;
    runtime.tools.addAll(runtime.external!.displayTools);
    if (selectedWorkspace?.id == workspaceId) {
      chats = [chat, ...chats.where((c) => c.id != chat.id)];
    }
    await saveExternal(runtime);
    return runtime;
  }

  Future<void> saveExternal(AgentChatRuntime runtime) async {
    await store.saveExternalChat(
      runtime.workspace.id,
      runtime.chat.id,
      runtime.external!.toJson(),
    );
    runtime.chat = await store.updateChat(
      runtime.workspace.id,
      runtime.chat.id,
      lastActivityAt: DateTime.now(),
    );
    if (selectedWorkspace?.id == runtime.workspace.id) {
      chats = [
        for (final chat in chats)
          chat.id == runtime.chat.id ? runtime.chat : chat,
      ]..sort((a, b) => b.activityAt.compareTo(a.activityAt));
    }
    runtime.tools
      ..clear()
      ..addAll(runtime.external!.displayTools);
    runtime.uiRevision++;
    _notify();
  }

  void externalChanged(AgentChatRuntime runtime) {
    runtime.uiRevision++;
    _notify();
  }

  Future<void> showExternal(AgentChatRuntime runtime) async {
    final current = selected;
    if (current != null &&
        current.chat.isDraft &&
        (current.composer.text.isNotEmpty ||
            current.composer.attachments.isNotEmpty)) {
      current.chat = await store.saveDraftChat(current.chat);
      await _persist(current);
      chats = [
        for (final chat in chats)
          chat.id == current.chat.id ? current.chat : chat,
      ];
    }
    if (selectedWorkspace?.id != runtime.workspace.id) {
      await selectWorkspace(runtime.workspace.id, restoreHistory: false);
    }
    await selectChat(runtime.chat.id);
  }

  Future<void> disconnectExternal() async {
    await selected?.disconnectExternal?.call();
  }

  void _notify() {
    _streamNotification?.cancel();
    _streamNotification = null;
    if (_disposed) return;
    _updateHostIdleTimer();
    notifyListeners();
  }

  void initializationFailed(Object error) {
    initializationError = _error(error);
    _notify();
  }

  Future<void> loadHistory() async {
    final runtime = selected;
    if (runtime == null) return;
    if (runtime.chat.isExternal) return;
    try {
      if (runtime._closingHost case final closing?) await closing;
      if (_disposed ||
          !identical(runtime, selected) ||
          runtime.starting ||
          runtime.pendingSends > 0 ||
          runtime.client?.isClosed == false) {
        return;
      }
      if (runtime.chat.sessionFile != null ||
          settings.providerId.isNotEmpty &&
              settings.modelId.isNotEmpty &&
              settings.mcpServers.any((server) => server.enabled)) {
        await _ensureClient(runtime);
      }
    } catch (error) {
      runtime.error = _error(error, runtime);
      _notify();
    }
  }

  Future<void> loadEarlierHistory(AgentChatRuntime runtime) async {
    final cursor = runtime.displayHistoryCursor;
    if (!identical(runtime, selected) ||
        cursor == null ||
        runtime.loadingEarlierHistory) {
      return;
    }
    runtime._readingHistory = true;
    runtime.loadingEarlierHistory = true;
    _notify();
    try {
      final client = runtime.client;
      if (client == null || client.isClosed) await _ensureClient(runtime);
      final active = runtime.client!;
      if (_disposed ||
          !runtime._readingHistory ||
          runtime.displayHistoryCursor != cursor) {
        return;
      }
      final page = await active.historyPage(cursor);
      if (_disposed ||
          !identical(runtime, selected) ||
          !identical(runtime.client, active) ||
          !runtime._readingHistory ||
          runtime.displayHistoryCursor != cursor) {
        return;
      }
      final earlier = _historyPage(page);
      if (runtime._focusedHistory case final focused?) {
        runtime._focusedHistory = (
          start: earlier.start,
          messages: [...earlier.messages, ...focused.messages],
          entries: [...earlier.entries, ...focused.entries],
        );
      } else {
        runtime.historyMessages = [
          ...earlier.messages,
          ...runtime.historyMessages,
        ];
        runtime.entries = [...earlier.entries, ...runtime.entries];
        runtime.historyOffset = earlier.start.offset;
        runtime.historyUserOffset = earlier.start.userOffset;
        runtime.historyCursor = earlier.start.cursor;
      }
    } finally {
      runtime.loadingEarlierHistory = false;
      _notify();
    }
  }

  Future<bool> openHistoryEntry(
    AgentChatRuntime runtime,
    String entryId,
  ) async {
    if (!identical(runtime, selected) || runtime.loadingEarlierHistory) {
      return false;
    }
    runtime.loadingEarlierHistory = true;
    _notify();
    try {
      final client = await _ensureClient(runtime);
      final branch = runtime._historyBranchRevision;
      final page = await client.historyAround(entryId);
      if (_disposed ||
          !identical(runtime, selected) ||
          !identical(runtime.client, client) ||
          runtime._historyBranchRevision != branch) {
        return false;
      }
      runtime._readingHistory = true;
      runtime._focusedHistory = _historyPage(page);
      runtime.uiRevision++;
      return true;
    } finally {
      runtime.loadingEarlierHistory = false;
      _notify();
    }
  }

  Future<void> loadHistoryIndex(AgentChatRuntime runtime) async {
    final client = runtime.client;
    final version = runtime.historyVersion;
    if (client == null ||
        version == null ||
        runtime.loadingHistoryIndex ||
        runtime._historyIndexVersion == version ||
        !identical(runtime, selected)) {
      return;
    }
    runtime.loadingHistoryIndex = true;
    final branch = runtime._historyBranchRevision;
    _notify();
    try {
      final result = await client.historyIndex();
      if (_disposed ||
          !identical(runtime, selected) ||
          !identical(runtime.client, client)) {
        return;
      }
      if (runtime._historyBranchRevision == branch) {
        runtime.historyIndex = _maps(result['historyIndex']);
        runtime._historyIndexVersion = result['historyVersion'] as String;
      }
    } finally {
      runtime.loadingHistoryIndex = false;
      _notify();
    }
    if (runtime.historyVersion != version) await loadHistoryIndex(runtime);
  }

  void setHistoryFollowing(AgentChatRuntime runtime, bool following) {
    if (!identical(runtime, selected)) return;
    runtime._readingHistory = !following;
    if (!following) return;
    final wasDetached = runtime.detachedHistory;
    runtime._focusedHistory = null;
    final trimmed = _trimHistory(runtime);
    if (wasDetached || trimmed) {
      runtime.uiRevision++;
      _notify();
    }
  }

  Future<void> initialize({
    bool restoreHistory = true,
    bool connectMcp = true,
  }) async {
    await store.ensureStarterSkills();
    settings = await store.readSettings();
    workspaces = await store.listWorkspaces();
    if (workspaces.isEmpty) {
      workspaces = [await store.createWorkspace(initialWorkspaceName)];
    }
    final workspace =
        workspaces
            .where((w) => w.id == settings.selectedWorkspaceId)
            .firstOrNull ??
        workspaces.first;
    await selectWorkspace(workspace.id, restoreHistory: restoreHistory);
    initialized = true;
    _notify();
    if (connectMcp && settings.mcpServers.any((server) => server.enabled)) {
      await loadHistory();
    }
  }

  Future<void> selectWorkspace(String id, {bool restoreHistory = true}) async {
    final revision = ++_selectionRevision;
    final workspace = await store.getWorkspace(id);
    var listed = await store.listChats(id);
    if (listed.isEmpty) listed = [_newDraft(id)];
    if (_disposed || revision != _selectionRevision) return;
    selectedWorkspace = workspace;
    chats = listed;
    final chat =
        listed.where((c) => c.id == workspace.lastSessionId).firstOrNull ??
        listed.first;
    await _selectChat(chat, revision, restoreHistory: restoreHistory);
    if (_disposed || revision != _selectionRevision) return;
    settings = await store.patchSettings({'selectedWorkspaceId': id});
    _notify();
  }

  Future<void> selectChat(String id) async {
    final chat = chats.firstWhere((c) => c.id == id);
    await _selectChat(chat, ++_selectionRevision);
  }

  Future<void> _selectChat(
    AgentChat chat,
    int revision, {
    bool restoreHistory = true,
  }) async {
    final previous = selected;
    if (previous != null && previous.chat.id != chat.id) {
      await flushComposerPersist(previous);
      await _clearSuggestion(previous);
    }
    await _discardOtherDrafts(chat.id);
    for (final runtime
        in _runtimes.values
            .where(
              (r) => !r.chat.isExternal && r.chat.id != chat.id && !_busy(r),
            )
            .toList()) {
      await _disconnectHost(runtime);
      runtime.messages = [];
      runtime.historyMessages = [];
      runtime.historyOffset = runtime.historyUserOffset = 0;
      runtime.historyCursor = null;
      runtime._recentHistory = null;
      runtime._focusedHistory = null;
      runtime._readingHistory = false;
      runtime.historyVersion = runtime._historyIndexVersion = null;
      runtime.historyIndex = const [];
      runtime.runLimitHit = null;
      runtime.tools.clear();
    }
    final workspace = await store.getWorkspace(chat.workspaceId);
    var runtime = _runtimes[chat.id];
    if (runtime == null) {
      runtime = AgentChatRuntime(
        workspace,
        chat,
        chat.isDraft
            ? const AgentComposerState()
            : await store.readComposer(workspace.id, chat.id),
      );
      if (runtime.composer.pending.isNotEmpty) {
        runtime.composer = AgentComposerState(
          text: runtime.composer.text,
          attachments: runtime.composer.attachments,
          interrupted: runtime.composer.interrupted,
          pending: [
            for (final item in runtime.composer.pending)
              {...item, 'recovered': true},
          ],
        );
      }
      _runtimes[chat.id] = runtime;
      if (chat.isExternal) {
        runtime.external = ExternalAgentSession.fromJson(
          await store.readExternalChat(workspace.id, chat.id),
        );
        runtime.tools.addAll(runtime.external!.displayTools);
      }
    }
    if (_disposed || revision != _selectionRevision) return;
    selected = runtime;
    runtime.external?.unread = false;
    runtime.external?.notice = null;
    if (!chat.isDraft) await _rememberChat(workspace.id, chat.id);
    _notify();
    // Restoring history is entirely local; no prompt or model call is made.
    if (restoreHistory) await loadHistory();
  }

  Future<void> createWorkspace(String name) async {
    final workspace = await store.createWorkspace(name);
    workspaces = await store.listWorkspaces();
    await selectWorkspace(workspace.id);
  }

  Future<void> renameWorkspace(String id, String name) async {
    await store.updateWorkspace(id, name: name);
    workspaces = await store.listWorkspaces();
    if (selectedWorkspace?.id == id) {
      selectedWorkspace = await store.getWorkspace(id);
    }
    _notify();
  }

  AgentChat _newDraft(String workspaceId) => AgentChat(
    id: const Uuid().v4(),
    workspaceId: workspaceId,
    title: initialChatName,
    createdAt: DateTime.now(),
    isDraft: true,
  );

  Future<void> _disconnectHost(AgentChatRuntime runtime) async {
    if (runtime._closingHost case final closing?) return closing;
    final subscription = runtime.subscription;
    final client = runtime.client;
    if (subscription == null && client == null) return;

    runtime.subscription = null;
    runtime.client = null;
    final closing = () async {
      try {
        await subscription?.cancel();
      } finally {
        await client?.close();
      }
    }();
    runtime._closingHost = closing;
    try {
      await closing;
    } finally {
      runtime._closingHost = null;
    }
  }

  Future<void> _closeRuntime(AgentChatRuntime runtime) async {
    _cancelComposerPersistTimer(runtime.chat.id);
    await runtime.disconnectExternal?.call();
    await _disconnectHost(runtime);
    _runtimes.remove(runtime.chat.id);
  }

  Future<void> _discardOtherDrafts(String selectedId) async {
    for (final runtime
        in _runtimes.values
            .where(
              (r) => r.chat.isDraft && r.chat.id != selectedId && !_busy(r),
            )
            .toList()) {
      // An OS import owns its original target until its final callback. Hide the
      // draft now, then remove any late attachment files when the import ends.
      _discardedDrafts.add(runtime);
      chats = chats.where((chat) => chat.id != runtime.chat.id).toList();
      if (runtime.importingImages == 0) {
        await _closeRuntime(runtime);
        _discardedDrafts.remove(runtime);
      }
      await store.discardDraftChat(runtime.workspace.id, runtime.chat.id);
    }
  }

  Future<void> _rememberChat(String workspaceId, String chatId) async {
    final updated = await store.updateWorkspace(
      workspaceId,
      lastSessionId: chatId,
    );
    if (selectedWorkspace?.id == workspaceId) selectedWorkspace = updated;
    workspaces = [
      for (final item in workspaces)
        if (item.id == workspaceId) updated else item,
    ];
  }

  Future<void> _refreshChats(String workspaceId) async {
    final listed = await store.listChats(workspaceId);
    if (selectedWorkspace?.id != workspaceId) return;
    final drafts = chats
        .where(
          (chat) =>
              chat.isDraft &&
              chat.workspaceId == workspaceId &&
              !listed.any((saved) => saved.id == chat.id),
        )
        .toList();
    chats = [...drafts, ...listed];
  }

  Future<void> _recordActivity(AgentChatRuntime runtime) async {
    runtime.chat = await store.updateChat(
      runtime.workspace.id,
      runtime.chat.id,
      lastActivityAt: DateTime.now(),
    );
    if (selectedWorkspace?.id != runtime.workspace.id) return;
    chats = [
      for (final chat in chats)
        if (chat.id == runtime.chat.id) runtime.chat else chat,
    ]..sort((a, b) => b.activityAt.compareTo(a.activityAt));
  }

  Future<void> createChat() async {
    final workspace = selectedWorkspace!;
    // Publish the draft before the first await, so rapid '+' clicks coalesce.
    final chat =
        chats.where((chat) => chat.isDraft).firstOrNull ??
        _newDraft(workspace.id);
    chats = [chat, ...chats.where((item) => !item.isDraft)];
    await selectChat(chat.id);
  }

  Future<void> renameChat(String id, String title) async {
    final workspace = selectedWorkspace!;
    final old = chats.firstWhere((chat) => chat.id == id);
    final chat = old.isDraft
        ? old.copyWith(title: title)
        : await store.updateChat(workspace.id, id, title: title);
    _runtimes[id]?.chat = chat;
    chats = [
      for (final item in chats)
        if (item.id == id) chat else item,
    ];
    await _runtimes[id]?.client?.rename(title);
    _notify();
  }

  Future<void> setChatPromptPrefix(AgentChat edited, String text) async {
    final runtime = _runtimes[edited.id];
    if (runtime == null) throw StateError('Chat missing');
    if (text == edited.systemPromptPrefix) return;
    if (runtime.chat.isDraft) {
      runtime.chat = await store.saveDraftChat(runtime.chat);
      await _persist(runtime);
      await _rememberChat(runtime.workspace.id, runtime.chat.id);
    }
    runtime.chat = await store.updateChat(
      runtime.workspace.id,
      runtime.chat.id,
      systemPromptPrefix: text,
      expectedSystemPromptPrefix: edited.systemPromptPrefix,
    );
    await _refreshChats(runtime.workspace.id);
    final client = runtime.client;
    if (client != null && !client.isClosed) {
      await client.setSystemPrompt(
        await store.effectiveSystemPrompt(
          runtime.workspace.id,
          forHost: true,
          chatPrefix: runtime.chat.systemPromptPrefix,
        ),
      );
    }
    _notify();
  }

  static bool _busy(AgentChatRuntime runtime) =>
      runtime.compacting ||
      runtime.running ||
      runtime.starting ||
      runtime.waitingForSlot ||
      runtime.pendingSends > 0;

  bool get _hostsIdle =>
      !_disposed &&
      !settings.panelExpanded &&
      _runtimes.values.every(
        (runtime) =>
            !_busy(runtime) &&
            runtime.importingImages == 0 &&
            runtime.queue.isEmpty &&
            runtime._suggestionCancels == 0 &&
            runtime.compactionReason == null &&
            runtime._closingHost == null &&
            !_deletingChats.contains(runtime.chat.id) &&
            !_deletingWorkspaces.contains(runtime.workspace.id),
      );

  void _updateHostIdleTimer() {
    if (_hostsIdle &&
        _runtimes.values.any((runtime) => runtime.client?.isClosed == false)) {
      _idleHostTimer ??= Timer(
        hostIdleTimeout,
        () => unawaited(_reapIdleHosts()),
      );
    } else {
      _idleHostTimer?.cancel();
      _idleHostTimer = null;
    }
  }

  Future<void> _reapIdleHosts() async {
    final timer = _idleHostTimer;
    bool stillIdle() =>
        identical(timer, _idleHostTimer) &&
        _hostsIdle &&
        _runtimes.values.every(
          (runtime) => runtime.client?.hasPendingRequests != true,
        );
    try {
      if (!stillIdle()) return;
      final runtimes = _runtimes.values
          .where((runtime) => runtime.client?.isClosed == false)
          .toList();
      await Future.wait(runtimes.map(_persist));
      if (!stillIdle()) return;
      await Future.wait([for (final runtime in runtimes) _reapHost(runtime)]);
    } catch (error) {
      AppLogger.w('Could not release idle Agent hosts: $error', 'NaiAgent');
    } finally {
      if (identical(timer, _idleHostTimer)) _idleHostTimer = null;
      _notify();
    }
  }

  Future<void> _reapHost(AgentChatRuntime runtime) {
    runtime.suggestion = null;
    runtime.suggestionAllowed = false;
    runtime._suggestionRevision++;
    return _disconnectHost(runtime);
  }

  Future<String> deleteChat(String chatId) async {
    final runtime = _runtimes[chatId];
    final workspaceId = runtime?.workspace.id ?? selectedWorkspace!.id;
    if (runtime != null && _busy(runtime)) throw StateError('running');
    if (runtime != null && runtime.importingImages > 0) {
      throw StateError('importing');
    }
    if (_deletingWorkspaces.contains(workspaceId) ||
        !_deletingChats.add(chatId)) {
      throw StateError('deleting');
    }
    try {
      final listed = selectedWorkspace?.id == workspaceId
          ? [...chats]
          : await store.listChats(workspaceId);
      final index = listed.indexWhere((chat) => chat.id == chatId);
      if (index < 0) throw StateError('Chat missing');
      final chat = listed[index];
      if (runtime != null) await _closeRuntime(runtime);
      if (selected?.chat.id == chatId) {
        final next = index + 1 < listed.length
            ? listed[index + 1]
            : index > 0
            ? listed[index - 1]
            : null;
        selected = null;
        if (next != null) await selectChat(next.id);
      }
      final entry = chat.isDraft
          ? await store.trashDraftChat(
              chat,
              runtime?.composer ?? const AgentComposerState(),
            )
          : await store.trashChat(workspaceId, chatId);
      final workspace = await store.getWorkspace(workspaceId);
      final remaining = await store.listChats(workspaceId);
      if (workspace.lastSessionId == chatId) {
        if (remaining.isEmpty) {
          final updated = await store.updateWorkspace(
            workspaceId,
            clearLastSessionId: true,
          );
          if (selectedWorkspace?.id == workspaceId) selectedWorkspace = updated;
          workspaces = [
            for (final item in workspaces)
              if (item.id == workspaceId) updated else item,
          ];
        } else {
          await _rememberChat(workspaceId, remaining.first.id);
        }
      }
      if (selectedWorkspace?.id == workspaceId) {
        chats = chats.where((item) => item.id != chatId).toList();
        await _refreshChats(workspaceId);
        if (selected == null) {
          if (chats.isEmpty) {
            await createChat();
          } else {
            await selectChat(chats.first.id);
          }
        }
      }
      return entry.id;
    } finally {
      _deletingChats.remove(chatId);
      _notify();
    }
  }

  Future<void> undoDeleteChat(String trashId) async {
    final entry = await store.readTrashEntry('chats', trashId);
    final draft = entry.isDraft ? await store.readTrashedDraft(trashId) : null;
    await store.restoreChat(trashId);
    workspaces = await store.listWorkspaces();
    if (selectedWorkspace?.id != entry.workspaceId) {
      await selectWorkspace(entry.workspaceId, restoreHistory: false);
    }
    await _refreshChats(entry.workspaceId);
    if (draft != null) {
      await _discardOtherDrafts(draft.chat.id);
      final workspace = await store.getWorkspace(entry.workspaceId);
      _runtimes[draft.chat.id] = AgentChatRuntime(
        workspace,
        draft.chat,
        draft.composer,
      );
      chats = [draft.chat, ...chats.where((chat) => !chat.isDraft)];
    }
    await selectChat(entry.chatId!);
    _notify();
  }

  Future<String> deleteWorkspace(String workspaceId) async {
    final owned = _runtimes.values
        .where((r) => r.workspace.id == workspaceId)
        .toList();
    if (owned.any(_busy)) throw StateError('running');
    if (owned.any((r) => r.importingImages > 0)) throw StateError('importing');
    if (owned.any((runtime) => _deletingChats.contains(runtime.chat.id)) ||
        !_deletingWorkspaces.add(workspaceId)) {
      throw StateError('deleting');
    }
    try {
      final listed = await store.listWorkspaces();
      if (!listed.any((workspace) => workspace.id == workspaceId)) {
        throw StateError('Workspace missing');
      }
      if (listed.length <= 1) throw StateError('last_workspace');
      for (final runtime in owned) {
        await _closeRuntime(runtime);
      }
      if (selectedWorkspace?.id == workspaceId) {
        selected = null;
        await selectWorkspace(
          listed.firstWhere((workspace) => workspace.id != workspaceId).id,
        );
      }
      final entry = await store.trashWorkspace(workspaceId);
      workspaces = await store.listWorkspaces();
      settings = await store.patchSettings({
        'selectedWorkspaceId': selectedWorkspace!.id,
      });
      return entry.id;
    } finally {
      _deletingWorkspaces.remove(workspaceId);
      _notify();
    }
  }

  Future<void> undoDeleteWorkspace(String trashId) async {
    final entry = await store.readTrashEntry('workspaces', trashId);
    await store.restoreWorkspace(trashId);
    workspaces = await store.listWorkspaces();
    await selectWorkspace(entry.workspaceId);
    _notify();
  }

  /// Restore from the settings trash view: unlike undo, keep the current
  /// selection and only refresh lists that may now contain the item.
  Future<void> restoreTrashed(AgentTrashKind kind, String id) async {
    switch (kind) {
      case AgentTrashKind.chat:
        await store.restoreChat(id);
      case AgentTrashKind.workspace:
        await store.restoreWorkspace(id);
      case AgentTrashKind.skill:
        throw ArgumentError('Skills are restored through the skill store');
    }
    workspaces = await store.listWorkspaces();
    if (selectedWorkspace case final workspace?) {
      await _refreshChats(workspace.id);
    }
    _notify();
  }

  Future<List<AgentChatSearchHit>> searchChats(String query) =>
      store.searchChats(selectedWorkspace!.id, query);

  Future<void> updateSettings(
    Map<String, dynamic> changes, {
    Map<String, dynamic>? expected,
    bool deferRuntime = false,
  }) async {
    final before = settings;
    settings = expected == null
        ? await store.patchSettings(changes)
        : await store.patchSettingsChecked(changes, expected: expected);
    if (deferRuntime) {
      skillFilesChanged();
      return;
    }
    if (before.providerId != settings.providerId ||
        before.modelId != settings.modelId) {
      for (final runtime in _runtimes.values) {
        runtime._clearVisionNotice();
        await _clearSuggestion(runtime);
      }
    }
    _notify();
    if (!before.panelExpanded && settings.panelExpanded) {
      unawaited(loadHistory());
    }
    if (changes.containsKey('cacheWarming') ||
        changes.containsKey('nextSuggestion')) {
      for (final runtime in _runtimes.values) {
        if (!settings.nextSuggestion) runtime.suggestion = null;
        final client = runtime.client;
        if (client != null && !client.isClosed) {
          _applyUsage(
            runtime,
            await refreshNaiAgentRuntimeSettings(client, settings),
          );
        }
      }
    }
    if (changes.containsKey('permissionMode')) {
      await Future.wait([
        for (final runtime in _runtimes.values)
          if (runtime.client != null && !runtime.client!.isClosed)
            () async {
              final client = runtime.client!;
              try {
                await client.setPermissionMode(settings.permissionMode);
                if (settings.permissionMode == 'readonly' && runtime.running) {
                  await _stopRuntime(runtime);
                }
              } catch (_) {
                await client.close();
                rethrow;
              }
            }(),
      ]);
    }
    if (changes.keys.any(
      {
        'customSystemPrompt',
        'globalInstructions',
        'systemPromptPrefix',
      }.contains,
    )) {
      for (final runtime in _runtimes.values) {
        if (runtime.client != null && !runtime.client!.isClosed) {
          await runtime.client!.setSystemPrompt(
            await store.effectiveSystemPrompt(
              runtime.workspace.id,
              forHost: true,
              chatPrefix: runtime.chat.systemPromptPrefix,
            ),
          );
        }
      }
    }
    _notify();
    if (changes.containsKey('mcpServers') && selected?.client == null) {
      await loadHistory();
    }
  }

  Future<void> setReasoningEffort(
    String? effort, {
    required String providerId,
    required String modelId,
  }) async {
    if (settings.providerId != providerId || settings.modelId != modelId) {
      throw StateError('Model selection changed');
    }
    await updateSettings({
      'reasoningEfforts': {settings.modelSelectionKey: effort},
    });
  }

  Future<void> refreshUsage(AgentChatRuntime runtime) async {
    final client = runtime.client;
    if (client == null || client.isClosed) return;
    final revision = runtime.usageRevision;
    final value = await client.state();
    if (_disposed ||
        runtime.client != client ||
        runtime.usageRevision != revision) {
      return;
    }
    _applyUsage(runtime, value);
    _notify();
  }

  Future<void> setWorkspacePrompt(
    String? text, {
    bool prefix = false,
    String? workspaceId,
    String? expectedWorkspaceId,
    bool checkPrompt = false,
    String? expectedPrompt,
    bool deferRuntime = false,
  }) async {
    final id = workspaceId ?? selectedWorkspace!.id;
    if (expectedWorkspaceId != null && expectedWorkspaceId != id) {
      throw StateError('Selected workspace changed while editing');
    }
    await store.updateWorkspace(
      id,
      customSystemPrompt: prefix ? null : text,
      resetPrompt: !prefix && text == null,
      checkPrompt: !prefix && checkPrompt,
      expectedPrompt: expectedPrompt,
      customSystemPromptPrefix: prefix ? text : null,
      resetPrefix: prefix && text == null,
      checkPrefix: prefix && checkPrompt,
      expectedPrefix: expectedPrompt,
      requireSelected: expectedWorkspaceId != null,
    );
    final updated = await store.getWorkspace(id);
    if (selectedWorkspace?.id == id) selectedWorkspace = updated;
    workspaces = [
      for (final workspace in workspaces)
        if (workspace.id == id) updated else workspace,
    ];
    if (deferRuntime) {
      skillFilesChanged(workspaceId: id);
      return;
    }
    for (final runtime in _runtimes.values.where((r) => r.workspace.id == id)) {
      if (runtime.client != null && !runtime.client!.isClosed) {
        await runtime.client!.setSystemPrompt(
          await store.effectiveSystemPrompt(
            id,
            forHost: true,
            chatPrefix: runtime.chat.systemPromptPrefix,
          ),
        );
      }
    }
    _notify();
  }

  Future<void> configureExtension(
    String path, {
    bool? enabled,
    bool remove = false,
  }) async {
    settings = await store.configureExtension(
      path,
      enabled: enabled,
      remove: remove,
    );
    _notify();
  }

  Future<void> configureSkill(
    String key, {
    String? workspaceId,
    bool? enabled,
    String? mode,
  }) async {
    settings = await store.configureSkill(
      key,
      workspaceId: workspaceId,
      enabled: enabled,
      mode: mode,
    );
    _notify();
  }

  Future<void> removeSkill(String key, {String? workspaceId}) async {
    settings = await store.removeSkill(key, workspaceId: workspaceId);
    _notify();
  }

  /// Folder changes are only visible to a fresh host; idle chats restart on next send.
  void skillFilesChanged({String? workspaceId}) {
    for (final runtime in _runtimes.values) {
      if (workspaceId != null && runtime.workspace.id != workspaceId) continue;
      runtime.extensionSignature = null;
    }
    _notify();
  }

  Future<void> mcpCommand(String action, {String? name}) async {
    final runtime = selected;
    if (runtime == null || runtime.running || runtime.starting) {
      throw StateError('Wait for the current Agent run or stop it first');
    }
    final client = await _ensureClient(runtime);
    _applyState(runtime, await client.mcpCommand(action, name: name));
    _notify();
  }

  Future<void> _clearSuggestion(
    AgentChatRuntime runtime, {
    bool onlyIfActive = false,
  }) async {
    final active = runtime.suggestionAllowed || runtime.suggestion != null;
    runtime.suggestion = null;
    runtime.suggestionAllowed = false;
    // An edit also invalidates permission that a pending send has yet to grant.
    runtime._suggestionRevision++;
    if (onlyIfActive && !active) return;
    final client = runtime.client;
    if (client != null && !client.isClosed) {
      runtime._suggestionCancels++;
      try {
        final response = await client.cancelSuggestion();
        final turn = response['forTurn'] as int?;
        if (turn != null && turn > runtime.suggestionTurn) {
          runtime.suggestionTurn = turn;
        }
      } finally {
        runtime._suggestionCancels--;
      }
    }
  }

  Future<void> acceptSuggestion() async {
    final runtime = selected;
    if (runtime == null ||
        runtime.composer.text.isNotEmpty ||
        runtime.suggestion == null) {
      return;
    }
    await saveComposer(runtime.suggestion!);
  }

  Future<void> saveComposer(String text) async {
    final runtime = selected;
    if (runtime == null) return;
    _cancelComposerPersistTimer(runtime.chat.id);
    // Clear synchronously before awaiting the transport; stale events cannot refill a draft.
    final cancelling = text != runtime.composer.text
        ? _clearSuggestion(runtime)
        : Future<void>.value();
    runtime._setComposerText(text);
    _notify();
    await _persist(runtime);
    await cancelling;
  }

  /// High-frequency typing entry point for the composer text field.
  ///
  /// Updates in-memory draft text synchronously, skips full sidebar rebuilds
  /// when send/command/suggestion state has not changed, and debounces disk
  /// persistence (flushed immediately before send, chat switch, or shutdown).
  Future<void> updateComposerDraft(String text) async {
    final runtime = selected;
    if (runtime == null) return;
    final previous = runtime.composer.text;
    final hadSuggestion = runtime.suggestion != null;
    if (text == previous) return;
    final cancelling = _clearSuggestion(runtime, onlyIfActive: true);
    final shouldNotify =
        hadSuggestion ||
        previous.isEmpty != text.isEmpty ||
        previous.trim().isEmpty != text.trim().isEmpty ||
        isBuiltinSlashCommand(previous) != isBuiltinSlashCommand(text);
    runtime._setComposerText(text);
    if (shouldNotify) _notify();
    if (!runtime.chat.isDraft &&
        identical(_runtimes[runtime.chat.id], runtime)) {
      final chatId = runtime.chat.id;
      _cancelComposerPersistTimer(chatId);
      _composerPersistTimers[chatId] = Timer(composerPersistDebounce, () {
        _composerPersistTimers.remove(chatId);
        if (_disposed || _closeFuture != null) return;
        if (!identical(_runtimes[chatId], runtime)) return;
        unawaited(_persist(runtime).catchError((Object _) {}));
      });
    }
    await cancelling;
  }

  Future<void> attach(
    String name,
    Uint8List bytes,
    String mimeType, {
    AgentChatRuntime? target,
  }) async {
    final runtime = target ?? selected!;
    checkImageImportTarget(runtime);
    final info = await inspectAgentAttachment(bytes);
    checkImageImportTarget(runtime);
    final attachment = await store.addAttachment(
      runtime.workspace.id,
      runtime.chat.id,
      name: name,
      bytes: bytes,
      mimeType: info.mimeType,
      width: info.width,
      height: info.height,
      metadata: info.metadata,
    );
    checkImageImportTarget(runtime);
    runtime.composer = AgentComposerState(
      text: runtime.composer.text,
      attachments: [...runtime.composer.attachments, attachment],
      pending: runtime.composer.pending,
      interrupted: runtime.composer.interrupted,
    );
    await _persist(runtime);
    _notify();
  }

  void checkImageImportTarget(AgentChatRuntime runtime) {
    if (_disposed ||
        _closeFuture != null ||
        !identical(_runtimes[runtime.chat.id], runtime)) {
      throw const AgentImageInputException('closed');
    }
  }

  /// Reserve the original conversation before the first OS/file await.
  Future<T> importImages<T>(
    AgentChatRuntime runtime,
    Future<T> Function() action, {
    int imageCount = 0,
  }) async {
    checkImageImportTarget(runtime);
    runtime.importingImages++;
    runtime.pendingImageCount += imageCount;
    _notify();
    try {
      return await action();
    } finally {
      runtime.importingImages--;
      runtime.pendingImageCount -= imageCount;
      if (runtime.importingImages == 0 && _discardedDrafts.remove(runtime)) {
        await _closeRuntime(runtime);
        await store.discardDraftChat(runtime.workspace.id, runtime.chat.id);
      }
      _notify();
    }
  }

  Future<void> removeAttachment(String id) async {
    final runtime = selected!;
    runtime.composer = AgentComposerState(
      text: runtime.composer.text,
      attachments: runtime.composer.attachments
          .where((a) => a.id != id)
          .toList(),
      pending: runtime.composer.pending,
      interrupted: runtime.composer.interrupted,
    );
    await _persist(runtime);
    _notify();
  }

  Future<PiHostClient> _ensureClient(AgentChatRuntime runtime) async {
    if (runtime.chat.isExternal) {
      throw const NaiAgentToolError(
        'external_session',
        'This conversation is controlled by an external Agent',
      );
    }
    if (runtime._closingHost case final closing?) await closing;
    if (_disposed ||
        _deletingChats.contains(runtime.chat.id) ||
        _deletingWorkspaces.contains(runtime.workspace.id) ||
        !identical(_runtimes[runtime.chat.id], runtime)) {
      throw StateError('deleting');
    }
    var client = runtime.client;
    final changed =
        runtime.providerId != settings.providerId ||
        runtime.modelId != settings.modelId ||
        runtime.reasoningEffort != settings.reasoningEffort ||
        runtime.modelRevision != readModelRevision() ||
        runtime.maxRequestsPerRun != settings.maxRequestsPerRun ||
        runtime.extensionSignature !=
            settings.extensionSignatureFor(runtime.workspace.id);
    if (client != null && !client.isClosed && (!changed || runtime.running)) {
      await _recordSessionFile(runtime, client);
      return client;
    }
    if (runtime.starting) {
      throw const NaiAgentToolError('starting', 'Agent session is starting');
    }
    runtime.starting = true;
    final starting = Completer<void>();
    runtime._starting = starting.future;
    _notify();
    try {
      await runtime.subscription?.cancel();
      await client?.close();
      final chat = runtime.chat;
      final file = chat.sessionFile == null
          ? null
          : File(
              p.join(runtime.workspace.agentDirectory.path, chat.sessionFile!),
            );
      final selection = settings;
      final revision = readModelRevision();
      client = await startClient(
        runtime.workspace,
        chat,
        selection,
        await store.effectiveSystemPrompt(
          runtime.workspace.id,
          forHost: true,
          chatPrefix: chat.systemPromptPrefix,
        ),
        file != null && await file.exists() ? file : null,
      );
      if (_disposed ||
          settings.providerId != selection.providerId ||
          settings.modelId != selection.modelId ||
          settings.reasoningEffort != selection.reasoningEffort ||
          settings.permissionMode != selection.permissionMode) {
        await client.close();
        throw StateError(
          _disposed
              ? 'Agent owner closed'
              : 'Agent selection changed during startup',
        );
      }
      runtime.suggestionTurn = -1;
      runtime.client = client;
      runtime.extensionStatus.clear();
      runtime.extensionWidgets.clear();
      runtime.extensionNotices.clear();
      if (runtime.providerId != selection.providerId ||
          runtime.modelId != selection.modelId ||
          runtime.modelRevision != revision) {
        runtime._clearVisionNotice();
      }
      runtime.providerId = selection.providerId;
      runtime.modelId = selection.modelId;
      runtime.reasoningEffort = selection.reasoningEffort;
      runtime.modelRevision = revision;
      runtime.maxRequestsPerRun = selection.maxRequestsPerRun;
      runtime.extensionSignature = selection.extensionSignatureFor(
        runtime.workspace.id,
      );
      _applyState(runtime, client.initialState);
      await _recordSessionFile(runtime, client);
      final meter = createMeter?.call();
      runtime.subscription = client.events.listen((event) {
        meter?.call(event);
        _event(runtime, event);
      });
      return client;
    } finally {
      runtime.starting = false;
      starting.complete();
      _notify();
    }
  }

  Future<void> _recordSessionFile(
    AgentChatRuntime runtime,
    PiHostClient client,
  ) async {
    final path = client.initialState['sessionFile'] as String?;
    if (path != null &&
        !runtime.chat.isDraft &&
        runtime.chat.sessionFile == null) {
      final sessionFile = File(path);
      // Pi may expand Windows short paths when reopening an existing session.
      final canonical = await sessionFile.exists()
          ? await sessionFile.resolveSymbolicLinks()
          : p.join(
              await sessionFile.parent.resolveSymbolicLinks(),
              p.basename(path),
            );
      final root = await runtime.workspace.agentDirectory
          .resolveSymbolicLinks();
      runtime.chat = await store.updateChat(
        runtime.workspace.id,
        runtime.chat.id,
        sessionFile: p.relative(canonical, from: root),
      );
    }
  }

  Future<bool> send({
    bool steer = false,
    Future<bool> Function(String)? onSlashAction,
  }) async {
    final input = selected?.composer.text ?? '';
    if (isBuiltinSlashCommand(input)) {
      return await sendSlashCommand(input, onAction: onSlashAction) ?? false;
    }
    return _send(steer: steer);
  }

  Future<bool?> sendSlashCommand(
    String text, {
    bool clearComposer = false,
    Future<bool> Function(String)? onAction,
  }) async {
    final runtime = selected;
    final revision = runtime?._composerRevision;
    final result = await executeSlashCommand(
      text,
      onAction: onAction,
      fromComposer: true,
    );
    if (result == true &&
        runtime != null &&
        runtime._composerRevision == revision &&
        identical(_runtimes[runtime.chat.id], runtime) &&
        (clearComposer || runtime.composer.text == text)) {
      runtime._setComposerText('');
      await _persist(runtime);
      _notify();
    }
    return result;
  }

  static bool isBuiltinSlashCommand(String text) {
    final name = RegExp(r'^/([a-z]+)(?:\s|$)').firstMatch(text.trim())?[1];
    return const {
      'new',
      'compact',
      'rename',
      'copy',
      'export',
      'model',
      'thinking',
      'history',
    }.contains(name);
  }

  /// null means a template/skill/ordinary prompt; builtins never reach Pi.
  Future<bool?> executeSlashCommand(
    String text, {
    Future<bool> Function(String)? onAction,
    bool fromComposer = false,
  }) async {
    final match = RegExp(
      r'^/([a-z]+)(?:\s+([\s\S]*))?$',
    ).firstMatch(text.trim());
    if (match == null) return null;
    final name = match[1]!, args = match[2]?.trim() ?? '';
    if (!const {
      'new',
      'compact',
      'rename',
      'copy',
      'export',
      'model',
      'thinking',
      'history',
    }.contains(name)) {
      return null;
    }
    if (selected == null || selected!.starting) return false;
    if (name != 'compact' && name != 'rename' && args.isNotEmpty) return false;
    switch (name) {
      case 'new':
        await createChat();
        return true;
      case 'compact':
        return _compact(
          args.isEmpty ? null : args,
          commandText: fromComposer ? text : null,
        );
      case 'model':
      case 'thinking':
      case 'history':
        selected!.localAction = name;
        selected!.localActionRevision++;
        _notify();
        return true;
      case 'rename':
        if (args.isEmpty) return false;
        await renameChat(selected!.chat.id, args);
        return true;
      default:
        return await onAction?.call(name) ?? false;
    }
  }

  /// Sends a standalone message without consuming or restoring over the draft.
  Future<bool> sendText(String text) => isBuiltinSlashCommand(text)
      ? executeSlashCommand(text).then((result) => result ?? false)
      : _send(text: text);

  /// Fork at a past user entry without consuming the bottom draft or its queue.
  /// Image indexes refer to the original content parts, not the image ordinal.
  Future<bool> resendFrom(
    String entryId,
    String text, {
    required List<int> keepImagePartIndexes,
  }) => _send(
    text: text,
    resendEntryId: entryId,
    keepImagePartIndexes: List.of(keepImagePartIndexes),
  );

  /// Resume the current failed/interrupted turn from the last healthy checkpoint
  /// in Pi's session tree (e.g. completed toolResult or user prompt), keeping
  /// all prior thinking, tool calls, tool results, and prompt-cache prefix intact.
  Future<bool> retryFromBreakpoint() async {
    final runtime = selected;
    if (runtime == null ||
        runtime._resending ||
        runtime.compacting ||
        runtime.running ||
        runtime.starting ||
        runtime.pendingSends > 0 ||
        _deletingChats.contains(runtime.chat.id) ||
        _deletingWorkspaces.contains(runtime.workspace.id) ||
        _discardedDrafts.contains(runtime) ||
        runtime.chat.isDraft) {
      return false;
    }
    final cancellingSuggestion = _clearSuggestion(runtime);
    final suggestionRevision = runtime._suggestionRevision;
    runtime.pendingSends++;
    runtime._resending = true;
    runtime.error = null;
    runtime.runLimitHit = null;
    runtime.running = true;
    _notify();
    try {
      await cancellingSuggestion;
      runtime.suggestionAllowed =
          runtime._suggestionRevision == suggestionRevision &&
          identical(selected, runtime);
      final client = await _ensureClient(runtime);
      if (!identical(selected, runtime) ||
          _disposed ||
          _deletingChats.contains(runtime.chat.id) ||
          _deletingWorkspaces.contains(runtime.workspace.id)) {
        runtime.running = false;
        return false;
      }
      runtime.error = null;
      runtime.runLimitHit = null;
      await _persist(runtime);
      await _recordActivity(runtime);
      _notify();
      final reply = await client.resume();
      if (_disposed || !identical(_runtimes[runtime.chat.id], runtime)) {
        return false;
      }
      final resumed = reply['resumed'] == true;
      _applyState(runtime, reply, resetHistory: resumed);
      runtime.running = false;
      await _persist(runtime);
      await _recordActivity(runtime);
      return resumed;
    } catch (error) {
      runtime.error = _error(error, runtime);
      runtime.running = false;
      await _persist(runtime);
      return false;
    } finally {
      runtime._resending = false;
      runtime.pendingSends--;
      _notify();
    }
  }

  Future<({String text, List<Map<String, dynamic>> images, String? notice})>
  _preparePrompt(
    AgentChatRuntime runtime,
    PiHostClient client,
    String text, {
    List<AgentAttachment> attachments = const [],
    List<Map<String, dynamic>> imageParts = const [],
    List<Map<String, dynamic>> manifestRows = const [],
  }) async {
    final images = <Map<String, dynamic>>[];
    final vision = (client.initialState['model'] as Map?)?['vision'] == true;
    Future<void> addImage(Uint8List bytes, String mimeType) async {
      final dimensions = NaiResolutionAdapter.readImageSize(bytes);
      if (dimensions == null || dimensions.$1 * dimensions.$2 > 64000000) {
        throw const NaiAgentToolError(
          'image_size',
          'Invalid image or more than 64 million pixels',
        );
      }
      if (!vision) return;
      final visual = await agentAttachmentVisualBytes(bytes, mimeType);
      final image = await optimizePromptAssistantImagePartForUpload(
        PromptAssistantImagePart(bytes: visual, mimeType: 'image/png'),
      );
      if (image.bytes.length > promptAssistantImageUploadMaxBytes) {
        throw const NaiAgentToolError(
          'image_size',
          'Image exceeds model upload limit',
        );
      }
      images.add({
        'type': 'image',
        'mimeType': image.mimeType,
        'data': base64Encode(image.bytes),
      });
    }

    for (final attachment in attachments) {
      await addImage(
        await store.readAttachment(runtime.workspace.id, attachment),
        attachment.mimeType,
      );
    }
    for (final part in imageParts) {
      await addImage(
        base64Decode(part['data'] as String),
        part['mimeType'] as String,
      );
    }
    final rows = [
      for (final row in manifestRows)
        {
          for (final key in ['name', 'path', 'width', 'height'])
            if (row.containsKey(key)) key: row[key],
        },
      for (final a in attachments)
        {
          'name': a.name,
          'path': a.relativePath,
          if (a.width != null) 'width': a.width,
          if (a.height != null) 'height': a.height,
        },
    ];
    final count = attachments.length + imageParts.length;
    return (
      text: '$text${agentAttachmentManifest(rows, vision: vision)}',
      images: images,
      notice: !vision && count > 0
          ? client.visionAccess.skippedAttachmentsNotice(count)
          : null,
    );
  }

  Future<bool> _send({
    bool steer = false,
    String? text,
    String? resendEntryId,
    List<int> keepImagePartIndexes = const [],
  }) async {
    final runtime = selected;
    if (runtime == null) return false;
    final resending = resendEntryId != null;
    final fromComposer = text == null;
    final original = fromComposer
        ? runtime.composer
        : AgentComposerState(text: text);
    if (runtime._resending ||
        runtime.compacting ||
        (!fromComposer && runtime.running) ||
        _deletingChats.contains(runtime.chat.id) ||
        _deletingWorkspaces.contains(runtime.workspace.id) ||
        _discardedDrafts.contains(runtime) ||
        (runtime.pendingSends > 0 && !runtime.running) ||
        runtime.starting ||
        runtime.importingImages > 0 ||
        (original.text.trim().isEmpty &&
            original.attachments.isEmpty &&
            (!resending || keepImagePartIndexes.isEmpty))) {
      return false;
    }
    if (resending && runtime.userMessageForEntry(resendEntryId) == null) {
      return false;
    }
    final cancellingSuggestion = _clearSuggestion(runtime);
    final suggestionRevision = runtime._suggestionRevision;
    final wasRunning = runtime.running;
    runtime.pendingSends++;
    runtime._resending = resending;
    runtime.error = null;
    runtime.runLimitHit = null;
    try {
      await cancellingSuggestion;
      runtime.suggestionAllowed =
          runtime._suggestionRevision == suggestionRevision &&
          identical(selected, runtime);
      if (runtime.chat.isDraft) {
        runtime.starting = true;
        try {
          runtime.chat = await store.saveDraftChat(runtime.chat);
          await _persist(runtime);
          await _rememberChat(runtime.workspace.id, runtime.chat.id);
          await _refreshChats(runtime.workspace.id);
        } finally {
          runtime.starting = false;
        }
      }
      final client = await _ensureClient(runtime);
      final imageParts = <Map<String, dynamic>>[];
      final manifestRows = <Map<String, dynamic>>[];
      if (resending) {
        final message = runtime.userMessageForEntry(resendEntryId);
        if (message == null) return false;
        final parts = message['content'] is List
            ? _maps(message['content'])
            : <Map<String, dynamic>>[];
        final keep = keepImagePartIndexes.toSet();
        if (keep.length != keepImagePartIndexes.length ||
            keep.any(
              (i) =>
                  i < 0 ||
                  i >= parts.length ||
                  parts[i]['type'] != 'image' ||
                  parts[i]['data'] is! String ||
                  parts[i]['mimeType'] is! String,
            )) {
          return false;
        }
        final rawText = message['content'] is String
            ? message['content'] as String
            : parts
                  .where((p) => p['type'] == 'text')
                  .map((p) => p['text'] ?? '')
                  .join('\n');
        final rows = agentAttachmentManifestRows(rawText);
        var imageIndex = 0;
        for (final (i, part) in parts.indexed) {
          if (part['type'] != 'image') continue;
          if (keep.contains(i)) {
            imageParts.add(part);
            if (rows.elementAtOrNull(imageIndex) case final row?) {
              manifestRows.add(row);
            }
          }
          imageIndex++;
        }
      }
      final prompt = await _preparePrompt(
        runtime,
        client,
        resending ? stripAgentAttachmentManifest(original.text) : original.text,
        attachments: original.attachments,
        imageParts: imageParts,
        manifestRows: manifestRows,
      );
      if (resending) {
        if (!identical(selected, runtime) ||
            _disposed ||
            _deletingChats.contains(runtime.chat.id) ||
            _deletingWorkspaces.contains(runtime.workspace.id) ||
            runtime.userMessageForEntry(resendEntryId) == null) {
          return false;
        }
        final navigation = await client.navigate(resendEntryId);
        _applyState(
          runtime,
          navigation,
          resetHistory: navigation['cancelled'] != true,
        );
        if (navigation['cancelled'] == true) return false;
      }
      if (fromComposer &&
          (runtime.importingImages > 0 ||
              original.text != runtime.composer.text ||
              jsonEncode(
                    original.attachments.map((a) => a.toJson()).toList(),
                  ) !=
                  jsonEncode(
                    runtime.composer.attachments
                        .map((a) => a.toJson())
                        .toList(),
                  ))) {
        throw const NaiAgentToolError(
          'composer_changed',
          'Input changed while preparing; send the current draft again',
        );
      }
      final visionNotice = prompt.notice;
      final noticeRevision = ++runtime._visionNoticeRevision;
      final queueId = resending ? null : const Uuid().v4();
      if (!resending) {
        runtime.composer = AgentComposerState(
          text: fromComposer ? '' : runtime.composer.text,
          attachments: fromComposer ? const [] : runtime.composer.attachments,
          interrupted: !fromComposer && runtime.composer.interrupted,
          pending: [
            ...runtime.composer.pending,
            {
              'queueId': queueId,
              'text': original.text,
              'behavior': steer ? 'steer' : 'followUp',
              'attachments': original.attachments
                  .map((a) => a.toJson())
                  .toList(),
            },
          ],
        );
      }
      // Client startup may have restored the previous run's terminal error.
      runtime.error = null;
      runtime.runLimitHit = null;
      runtime.running = true;
      if (visionNotice != null) runtime.visionNotice = visionNotice;
      await _persist(runtime);
      await _recordActivity(runtime);
      _notify();
      final responding = client.prompt(
        prompt.text,
        images: prompt.images.isEmpty ? null : prompt.images,
        steer: steer,
        queueId: queueId,
      );
      // Edits/selection changes during async image/client preparation must also
      // cancel the host request that has just been dispatched.
      final reply = (await Future.wait([
        responding,
        if (!runtime.suggestionAllowed ||
            !identical(selected, runtime) ||
            runtime.composer.text.isNotEmpty)
          _clearSuggestion(runtime).then((_) => <String, dynamic>{}),
      ])).first;
      _applyState(runtime, reply);
      if (runtime._visionNoticeRevision == noticeRevision &&
          (visionNotice != null || runtime.error == null)) {
        runtime.visionNotice = visionNotice;
      }
      if (!wasRunning) {
        if (!resending &&
            runtime.chat.title == initialChatName &&
            original.text.trim().isNotEmpty) {
          final title = visibleAgentUserText(
            original.text,
          ).trim().replaceAll(RegExp(r'\s+'), ' ');
          runtime.chat = await store.updateChat(
            runtime.workspace.id,
            runtime.chat.id,
            title: title.characters.take(32).toString(),
          );
          await client.rename(runtime.chat.title);
          if (selectedWorkspace?.id == runtime.workspace.id) {
            await _refreshChats(runtime.workspace.id);
          }
        }
        runtime.running = false;
      }
      await _persist(runtime);
      await _recordActivity(runtime);
      return true;
    } catch (error) {
      runtime.error = _error(error, runtime);
      if (!wasRunning) runtime.running = false;
      await _persist(runtime);
      return false;
    } finally {
      runtime._resending = false;
      runtime.pendingSends--;
      _notify();
    }
  }

  Future<void> retryNow(AgentChatRuntime runtime, int waitId) async {
    final progress = runtime.retryProgress;
    if (runtime != selected || !runtime.running || progress?.waitId != waitId) {
      return;
    }
    runtime.retryProgress = (
      attempt: progress!.attempt,
      limit: progress.limit,
      waitId: null,
    );
    _notify();
    await runtime.client?.retryNow(waitId);
  }

  Future<void> stop() => _stopRuntime(selected!);

  Future<void> _stopRuntime(AgentChatRuntime runtime) async {
    if (runtime.external != null) {
      for (final token in runtime.externalCalls.values) {
        token.cancel();
      }
      return;
    }
    if (runtime.compacting) return;
    final recovered = [
      for (final item in runtime.composer.pending) {...item, 'recovered': true},
    ];
    runtime.composer = AgentComposerState(
      text: runtime.composer.text,
      attachments: runtime.composer.attachments,
      pending: recovered,
    );
    await _clearSuggestion(runtime);
    await runtime.client?.abort();
    runtime.running = false;
    runtime.waitingForSlot = false;
    runtime.queue = [];
    runtime.composer = AgentComposerState(
      text: runtime.composer.text,
      attachments: runtime.composer.attachments,
      pending: runtime.composer.pending,
    );
    await _persist(runtime);
    _notify();
  }

  Future<void> editQueue(
    String id, {
    String? text,
    bool remove = false,
    bool steer = false,
  }) async {
    final runtime = selected!;
    final reply = await runtime.client!.editQueue(
      id,
      text: text,
      remove: remove,
      steer: steer,
    );
    final pending = [
      for (final item in runtime.composer.pending)
        if (item['queueId'] != id || !remove)
          item['queueId'] == id
              ? {
                  ...item,
                  if (text != null) 'text': text,
                  if (steer) 'behavior': 'steer',
                }
              : item,
    ];
    runtime.composer = AgentComposerState(
      text: runtime.composer.text,
      attachments: runtime.composer.attachments,
      pending: pending,
    );
    runtime.queue = _maps(reply['queue']);
    await _persist(runtime);
    _notify();
  }

  Future<void> restorePending(String id) async {
    if (_disposed || _closeFuture != null) return;
    final runtime = selected!;
    final item = runtime.composer.pending.firstWhere((p) => p['queueId'] == id);
    final revision = runtime._composerRevision;
    if (runtime.composer.text.isNotEmpty ||
        runtime.composer.attachments.isNotEmpty) {
      throw const NaiAgentToolError(
        'composer_not_empty',
        'Save or send the current draft before restoring another message',
      );
    }
    if (runtime.queue.any((p) => p['queueId'] == id)) {
      await runtime.client!.editQueue(id, remove: true);
      if (_disposed ||
          _closeFuture != null ||
          !identical(_runtimes[runtime.chat.id], runtime)) {
        return;
      }
      runtime.queue.removeWhere((p) => p['queueId'] == id);
      // The host no longer owns this message. Keep it recoverable if the user
      // edited the composer or a host state update already removed its row.
      final current = runtime.composer;
      runtime.composer = AgentComposerState(
        text: current.text,
        attachments: current.attachments,
        interrupted: current.interrupted,
        wasRunning: current.wasRunning,
        pending: [
          for (final pending in current.pending)
            pending['queueId'] == id
                ? {...pending, 'recovered': true}
                : pending,
          if (!current.pending.any((pending) => pending['queueId'] == id))
            {...item, 'recovered': true},
        ],
      );
      if (revision != runtime._composerRevision) {
        await _persist(runtime);
        _notify();
        return;
      }
    }
    runtime.composer = AgentComposerState(
      text: item['text'] as String? ?? '',
      attachments: [
        for (final attachment in item['attachments'] as List? ?? [])
          AgentAttachment.fromJson(
            Map<String, dynamic>.from(attachment as Map),
          ),
      ],
      pending: runtime.composer.pending
          .where((p) => p['queueId'] != id)
          .toList(),
    );
    await _persist(runtime);
    _notify();
  }

  Future<void> compact([String? instructions]) async {
    await _compact(instructions);
  }

  Future<bool> _compact(String? instructions, {String? commandText}) async {
    final runtime = selected;
    if (runtime == null || _busy(runtime)) return false;
    runtime.compacting = true;
    runtime.error = null;
    final submitted = runtime.composer.text == commandText ? commandText : null;
    if (submitted != null) runtime._setComposerText('');
    final revision = runtime._composerRevision;
    _notify();

    var completed = false;
    try {
      final client = await _ensureClient(runtime);
      if (submitted != null) await _persist(runtime);
      runtime.runLimitHit = null;
      runtime.running = true;
      _applyState(runtime, await client.compact(instructions));
      runtime.runLimitHit = null;
      runtime.error = null;
      completed = true;
      return true;
    } catch (error) {
      runtime.error = _error(error, runtime);
      return false;
    } finally {
      if (!completed &&
          submitted != null &&
          runtime._composerRevision == revision) {
        runtime._setComposerText(submitted);
      }
      runtime.running = false;
      runtime.compacting = false;
      _notify();
      await _persist(runtime);
    }
  }

  Future<Uint8List> exportSession(AgentChatRuntime runtime) async {
    if (runtime.running) {
      throw const NaiAgentToolError(
        'busy',
        'Wait for the current run before exporting',
      );
    }
    final relative = runtime.chat.sessionFile;
    if (relative == null) throw const FormatException('No saved session');
    final file = File(p.join(runtime.workspace.agentDirectory.path, relative));
    final canonical = await file.resolveSymbolicLinks();
    final root = await runtime.workspace.sessions.resolveSymbolicLinks();
    if (!p.isWithin(root, canonical)) {
      throw const FormatException('Session leaves workspace');
    }
    final bytes = await File(canonical).readAsBytes();
    final header = jsonDecode(utf8.decode(bytes).split('\n').first) as Map;
    if (header['type'] != 'session' ||
        header['cwd'] is! String ||
        await Directory(header['cwd'] as String).resolveSymbolicLinks() !=
            await runtime.workspace.directory.resolveSymbolicLinks()) {
      throw const FormatException('Session belongs to another workspace');
    }
    return bytes;
  }

  void _event(AgentChatRuntime runtime, Map<String, dynamic> envelope) {
    if (_disposed) return;
    if (envelope['type'] == 'suggestion') {
      final turn = envelope['forTurn'] as int;
      if (turn < runtime.suggestionTurn) return;
      runtime.suggestionTurn = turn;
      final text = envelope['text'] as String;
      final suggestion =
          settings.nextSuggestion &&
              runtime.suggestionAllowed &&
              runtime._suggestionCancels == 0 &&
              identical(selected, runtime) &&
              runtime.composer.text.isEmpty &&
              text.isNotEmpty
          ? text
          : null;
      if (runtime.suggestion != suggestion) {
        runtime.suggestion = suggestion;
        runtime.uiRevision++;
        _notify();
      }
      return;
    }
    runtime.recordActivityEvent(envelope);
    runtime.uiRevision++;
    if (envelope['type'] == 'usage') _applyUsage(runtime, envelope);
    if (envelope['type'] == 'extension_error') {
      runtime.runLimitHit = null;
      runtime.error =
          '${currentL10n.naiAgent_extensionError}\n${envelope['message'] ?? ''}';
    }
    if (envelope['type'] == 'extension_ui') {
      final key = envelope['key'] as String? ?? '';
      switch (envelope['method']) {
        case 'notify':
          final text = '${envelope['message'] ?? ''}';
          if (!runtime.extensionNotices.contains(text)) {
            runtime.extensionNotices.add(text);
            if (runtime.extensionNotices.length > 4) {
              runtime.extensionNotices.removeAt(0);
            }
          }
        case 'setStatus':
          if (envelope['text'] is String) {
            runtime.extensionStatus[key] = envelope['text'] as String;
          } else {
            runtime.extensionStatus.remove(key);
          }
        case 'setWidget':
          if (envelope['lines'] is List) {
            runtime.extensionWidgets[key] = List<String>.from(
              envelope['lines'] as List,
            );
          } else {
            runtime.extensionWidgets.remove(key);
          }
      }
    }
    if (envelope['waitingForSlot'] case final bool waiting) {
      runtime.waitingForSlot = waiting;
    }
    if (envelope['type'] == 'closed') {
      runtime.waitingForSlot = false;
      runtime.running = false;
      runtime.runLimitHit = null;
      runtime.error = currentL10n.naiAgent_interrupted;
      runtime.composer = AgentComposerState(
        text: runtime.composer.text,
        attachments: runtime.composer.attachments,
        pending: runtime.composer.pending,
        interrupted: true,
      );
      unawaited(_persist(runtime));
    }
    if (envelope['type'] == 'resume_started') {
      _applyState(runtime, envelope, resetHistory: true);
      runtime._resending = false;
      _notify();
      return;
    }
    if (envelope['type'] == 'queue' && !runtime._resending) {
      final queue = _maps(envelope['queue']);
      final remaining = queue.map((item) => item['queueId']).toSet();
      final consumed = {
        ...envelope['consumedQueueIds'] as List? ?? [],
        for (final item in runtime.queue)
          if (!remaining.contains(item['queueId'])) item['queueId'],
      };
      runtime.queue = queue;
      runtime.composer = AgentComposerState(
        text: runtime.composer.text,
        attachments: runtime.composer.attachments,
        pending: runtime.composer.pending
            .where(
              (item) =>
                  item['recovered'] == true ||
                  !consumed.contains(item['queueId']),
            )
            .toList(),
        interrupted: runtime.composer.interrupted,
      );
      unawaited(_persist(runtime));
    }
    final event = envelope['event'] as Map?;
    if (event != null) {
      final type = event['type'];
      if (type == 'agent_settled') {
        final error = runtime._pendingAssistantError;
        if (event['aborted'] != true && error != null) {
          _applyAssistantError(runtime, error);
        }
        runtime._pendingAssistantError = null;
      }
      runtime.recordRetryEvent(event);
      if (type == 'compaction_start') {
        runtime.compactionReason = event['reason'] as String?;
      }
      if (type == 'compaction_end') {
        final reason = event['reason'] ?? runtime.compactionReason;
        final result = event['result'];
        if ((reason == 'threshold' || reason == 'overflow') && result is Map) {
          runtime.autoCompactions.add(AgentChatRuntime.compactionKey(result));
        }
        runtime.compactionReason = null;
        unawaited(_refreshAfterCompaction(runtime));
      }
      if (type == 'message_start') {
        final message = Map<String, dynamic>.from(event['message'] as Map);
        runtime.messages = [...runtime.messages, message];
      }
      if (type == 'message_update' || type == 'message_end') {
        final message = Map<String, dynamic>.from(event['message'] as Map);
        if (message['role'] == 'assistant') {
          if (message['stopReason'] == 'error') {
            if (runtime.running) {
              // Pi reports the attempt before deciding whether to retry it.
              runtime._pendingAssistantError = message;
            } else {
              _applyAssistantError(runtime, message);
            }
          } else if (type == 'message_end') {
            runtime._pendingAssistantError = null;
          }
        }
        final key = AgentChatRuntime._messageKey(message);
        final index = runtime.messages.lastIndexWhere(
          (m) => AgentChatRuntime._messageKey(m) == key,
        );
        if (index >= 0) {
          runtime.messages = [
            for (var i = 0; i < runtime.messages.length; i++)
              i == index ? message : runtime.messages[i],
          ];
        }
      }
      if (type == 'tool_execution_start' ||
          type == 'tool_execution_update' ||
          type == 'tool_execution_end') {
        final id = event['toolCallId'] as String;
        runtime.tools[id] = {
          ...?runtime.tools[id],
          ...Map<String, dynamic>.from(event),
        };
      }
    }
    final delta = event?['assistantMessageEvent'] as Map?;
    if (event?['type'] == 'message_update' &&
        const {
          'thinking_delta',
          'text_delta',
          'toolcall_delta',
        }.contains(delta?['type'])) {
      // Process every event immediately; only the UI publication is coalesced.
      _streamNotification ??= Timer(const Duration(milliseconds: 100), _notify);
    } else {
      _notify();
    }
  }

  Future<void> _refreshAfterCompaction(AgentChatRuntime runtime) async {
    final client = runtime.client;
    if (client == null) return;
    try {
      final atRequest = Set<Map<String, dynamic>>.identity()
        ..addAll(runtime.messages);
      final state = await client.state();
      if (_disposed || !identical(runtime.client, client)) return;
      // state() is a snapshot. Replay messages arriving after its request so an
      // auto-compaction refresh cannot erase a concurrently streamed answer.
      final latest = runtime.messages;
      _applyState(runtime, state);
      final replayed = List<Map<String, dynamic>>.of(runtime.messages);
      var changed = false;
      for (final message in latest.where((m) => !atRequest.contains(m))) {
        if (message['role'] == 'compactionSummary') continue;
        if (message['timestamp'] == null) continue;
        final key = AgentChatRuntime._messageKey(message);
        final index = replayed.indexWhere(
          (m) => AgentChatRuntime._messageKey(m) == key,
        );
        if (index >= 0) {
          replayed[index] = message;
        } else {
          replayed.add(message);
        }
        changed = true;
      }
      if (changed) runtime.messages = replayed;
      _notify();
    } catch (_) {
      // Best-effort read refresh; never turn compaction into a model request.
    }
  }

  void dismissExtensionNotices(AgentChatRuntime runtime) {
    runtime.extensionNotices.clear();
    runtime._clearVisionNotice();
    _notify();
  }

  static List<Map<String, dynamic>> _maps(dynamic value) => [
    for (final item in value as List? ?? [])
      Map<String, dynamic>.from(item as Map),
  ];

  static _HistoryPosition _historyPosition(Map value) => (
    offset: value['historyOffset'] as int,
    userOffset: value['historyUserOffset'] as int,
    cursor: value['historyCursor'] as String?,
  );

  static _HistoryPage _historyPage(Map value) => (
    start: _historyPosition(value),
    messages: _maps(value['historyMessages']),
    entries: _maps(value['entries']),
  );

  static bool _trimHistory(AgentChatRuntime runtime) {
    final recent = runtime._recentHistory;
    if (recent == null || recent.offset <= runtime.historyOffset) return false;
    final drop = recent.offset - runtime.historyOffset;
    for (final message in runtime.historyMessages.take(drop)) {
      if (message['role'] != 'assistant') continue;
      for (final part in _maps(message['content'])) {
        if (part['type'] == 'toolCall') runtime.tools.remove(part['id']);
      }
    }
    runtime.historyMessages = runtime.historyMessages.sublist(drop);
    runtime.entries = runtime.entries
        .where((entry) => (entry['historyIndex'] as int) >= recent.offset)
        .toList();
    runtime.historyOffset = recent.offset;
    runtime.historyUserOffset = recent.userOffset;
    runtime.historyCursor = recent.cursor;
    return true;
  }

  void _applyUsage(AgentChatRuntime runtime, Map<String, dynamic> value) {
    runtime.cacheWarming = Map<String, dynamic>.from(
      value['cacheWarming'] as Map? ?? runtime.cacheWarming,
    );
    runtime.usageRevision++;
    runtime.stats = Map<String, dynamic>.from(value['stats'] as Map? ?? {});
    runtime.context = Map<String, dynamic>.from(value['context'] as Map? ?? {});
  }

  void _applyState(
    AgentChatRuntime runtime,
    Map<String, dynamic> value, {
    bool resetHistory = false,
  }) {
    runtime.commands = _maps(value['commands']);
    runtime.mcpStatus = value['mcpStatus'] as String? ?? runtime.mcpStatus;
    runtime.uiRevision++;
    runtime.messages = _maps(value['messages']);
    if (resetHistory) {
      runtime._historyBranchRevision++;
      runtime._focusedHistory = null;
      runtime._readingHistory = false;
      runtime._historyIndexVersion = null;
      runtime.historyIndex = const [];
    }
    runtime.historyVersion = value['historyVersion'] as String?;
    final window = value['historyWindow'] as Map?;
    runtime._recentHistory = window == null ? null : _historyPosition(window);
    final historyOffset = value['historyOffset'] as int? ?? 0;
    final prefix = historyOffset - runtime.historyOffset;
    // A fresh tail can advance past older pages the sidebar has already read.
    final keepPrefix =
        !resetHistory && prefix > 0 && prefix <= runtime.historyMessages.length;
    runtime.historyMessages = [
      if (keepPrefix) ...runtime.historyMessages.take(prefix),
      ..._maps(value['historyMessages']),
    ];
    runtime.entries = [
      if (keepPrefix)
        ...runtime.entries.takeWhile(
          (e) => (e['historyIndex'] as int) < historyOffset,
        ),
      ..._maps(value['entries']),
    ];
    if (!keepPrefix) {
      runtime.historyOffset = historyOffset;
      runtime.historyUserOffset = value['historyUserOffset'] as int? ?? 0;
      runtime.historyCursor = value['historyCursor'] as String?;
    }
    if (!runtime._readingHistory || runtime.detachedHistory) {
      _trimHistory(runtime);
    }
    final lastAssistant = value.containsKey('historyOffset')
        ? value['lastAssistantError'] as Map<String, dynamic>?
        : runtime.messages.where((m) => m['role'] == 'assistant').lastOrNull;
    if (!runtime.retrying &&
        value['streaming'] != true &&
        lastAssistant?['stopReason'] == 'error') {
      _applyAssistantError(runtime, lastAssistant!);
    }
    if (!runtime._resending) runtime.queue = _maps(value['queue']);
    _applyUsage(runtime, value);
    runtime.userEntries = _maps(value['userMessages']);
    if (runtime._resending) return;
    final pendingIds = runtime.queue.map((item) => item['queueId']).toSet();
    runtime.composer = AgentComposerState(
      text: runtime.composer.text,
      attachments: runtime.composer.attachments,
      pending: runtime.composer.pending
          .where(
            (item) =>
                item['recovered'] == true ||
                pendingIds.contains(item['queueId']),
          )
          .toList(),
      interrupted: runtime.composer.interrupted,
    );
  }

  Future<void> _persist(AgentChatRuntime runtime) {
    _cancelComposerPersistTimer(runtime.chat.id);
    return runtime.chat.isDraft ||
            !identical(_runtimes[runtime.chat.id], runtime)
        ? Future.value()
        : store.saveComposer(
            runtime.workspace.id,
            runtime.chat.id,
            AgentComposerState(
              text: runtime.composer.text,
              attachments: runtime.composer.attachments,
              pending: runtime.composer.pending,
              interrupted: runtime.composer.interrupted,
              wasRunning: runtime.running,
            ),
          );
  }

  // Pi can serialize this as an assistant error, or reject the prompt itself.
  // Match the host's stable phrase, allowing Pi's "Error: " prefix.
  static const _runLimitMarker = 'Run request limit reached';

  bool _recordRunLimit(AgentChatRuntime runtime, Object? error) {
    if (!error.toString().contains(_runLimitMarker)) return false;
    runtime.runLimitHit =
        runtime.maxRequestsPerRun ?? settings.maxRequestsPerRun;
    runtime.error = null;
    return true;
  }

  void _applyAssistantError(
    AgentChatRuntime runtime,
    Map<String, dynamic> message,
  ) {
    if (_recordRunLimit(runtime, message['errorMessage'])) return;
    runtime.runLimitHit = null;
    final detail = '${message['errorMessage'] ?? ''}';
    final l = currentL10n;
    runtime.error = detail.contains('STUDIO_EMPTY_RESPONSE:')
        ? l.naiAgent_emptyResponse
        : detail.contains('STUDIO_IMAGE_BUDGET:')
        ? l.naiAgent_imageRequestTooLarge
        : '${l.naiAgent_error}\n$detail';
  }

  String? _error(Object error, [AgentChatRuntime? runtime]) {
    if (runtime != null) {
      if (_recordRunLimit(runtime, error)) return null;
      runtime.runLimitHit = null;
    }
    final l = currentL10n;
    if (error is NaiAgentToolError) {
      return switch (error.code) {
        'vision_disabled' || 'vision_unavailable' =>
          (runtime?.client?.visionAccess ?? const NaiAgentVisionAccess())
              .unavailableMessage,
        'image_size' => l.naiAgent_imageLimit,
        'composer_changed' => l.naiAgent_inputChanged,
        'composer_not_empty' => l.naiAgent_composerNotEmpty,
        _ => error.message,
      };
    }
    if (error is FileSystemException && error.message.contains('runtime')) {
      return l.naiAgent_runtimeMissing;
    }
    return l.naiAgent_error;
  }

  Future<void> close() => _closeFuture ??= _close();
  Future<void> _close() async {
    _disposed = true;
    for (final timer in _composerPersistTimers.values) {
      timer.cancel();
    }
    _composerPersistTimers.clear();
    _streamNotification?.cancel();
    _streamNotification = null;
    _idleHostTimer?.cancel();
    _idleHostTimer = null;
    await ready;
    await Future.wait(
      _runtimes.values.toList().map((runtime) async {
        for (final token in runtime.externalCalls.values) {
          token.cancel();
        }
        if (runtime.external != null) await saveExternal(runtime);
        await runtime._starting;
        await _persist(runtime);
        await _disconnectHost(runtime);
        if (runtime.chat.isDraft) {
          await store.discardDraftChat(runtime.workspace.id, runtime.chat.id);
        }
      }),
    );
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
