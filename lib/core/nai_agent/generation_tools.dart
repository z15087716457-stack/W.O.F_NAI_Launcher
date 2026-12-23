import 'package:uuid/uuid.dart';
import '../../data/models/image/image_params.dart';
import '../utils/max_enhance_utils.dart';
import 'agent_tool.dart';

class NaiAgentConversationOwner {
  const NaiAgentConversationOwner(this.workspaceId, this.chatId);
  final String workspaceId, chatId;
}

class NaiAgentGenerationInput {
  NaiAgentGenerationInput({
    required this.raw,
    required this.effective,
    required this.draftVersion,
    required this.batchSize,
    required this.billing,
    required this.accountId,
    required this.accountName,
    required this.endpoint,
    this.promptContextVersion = '',
    this.workflowGuard,
    this.localEnhance,
    this.blockedReason,
    this.sourceOperation,
    this.sourceImageId,
  });
  final ImageParams raw, effective;
  final String draftVersion, accountName, endpoint, promptContextVersion;
  final String? accountId, blockedReason;
  final String? sourceOperation, sourceImageId;
  final int batchSize;
  final Map<String, dynamic> billing;
  final Object? workflowGuard;
  final Map<String, dynamic>? localEnhance;
  int get estimate => billing['estimated_anlas'] as int;
  int? get balance => billing['balance_anlas'] as int?;
  ({int width, int height}) get outputSize =>
      effective.upscaledEnhance &&
          MaxEnhanceMath.isEligible(
            effective.model,
            effective.width,
            effective.height,
          )
      ? MaxEnhanceMath.targetSize(effective.width, effective.height)
      : (width: effective.width, height: effective.height);
  bool sameRequest(NaiAgentGenerationInput other) =>
      draftVersion == other.draftVersion &&
      accountId == other.accountId &&
      endpoint == other.endpoint &&
      batchSize == other.batchSize &&
      sourceOperation == other.sourceOperation &&
      sourceImageId == other.sourceImageId &&
      raw.copyWith(advancedOptionsExpanded: false) ==
          other.raw.copyWith(advancedOptionsExpanded: false) &&
      // Native random aliases may resolve differently at every read. Guard
      // their definitions, not a transient random projection of those aliases.
      promptContextVersion == other.promptContextVersion &&
      workflowGuard == other.workflowGuard &&
      estimate == other.estimate &&
      balance == other.balance &&
      billing['per_request_anlas'] == other.billing['per_request_anlas'] &&
      billing['encoding_anlas'] == other.billing['encoding_anlas'];
}

class NaiAgentGenerationQuote {
  NaiAgentGenerationQuote({
    required this.id,
    required this.input,
    required this.params,
    required this.expiresAt,
  });
  final String id;
  final NaiAgentGenerationInput input;
  final Map<String, dynamic> params;
  final DateTime expiresAt;
  bool reserved = false;
  bool autoApproved = false;
  Map<String, dynamic> toJson({bool automatic = false}) => {
    'quote_id': id,
    'expires_at': expiresAt.toIso8601String(),
    'action': input.raw.action.name,
    'account_name': input.accountName,
    'draft_version': input.draftVersion,
    'model': input.effective.model,
    'model_constraints': input.effective.modelSpec.requestConstraints,
    'width': input.outputSize.width,
    'height': input.outputSize.height,
    if (input.sourceOperation != null) ...{
      'source_operation': input.sourceOperation,
      'source_image_id': input.sourceImageId,
      'request_width': input.effective.width,
      'request_height': input.effective.height,
      'strength': input.effective.strength,
      'noise': input.effective.noise,
      'max_enhance': input.effective.upscaledEnhance,
      'prompt': input.effective.prompt,
      'negative_prompt': input.effective.negativePrompt,
    },
    'steps': input.effective.steps,
    'sampler': input.effective.sampler,
    'requests': input.raw.nSamples,
    'images_per_request': input.batchSize,
    'samples': input.raw.nSamples * input.batchSize,
    ...input.billing,
    'local_enhance': input.localEnhance,
    'can_generate': input.blockedReason == null,
    'blocked_reason': input.blockedReason,
    'authorization': automatic
        ? 'full_access_policy'
        : 'explicit_user_button_required',
  };
}

class NaiAgentGenerationRun {
  NaiAgentGenerationRun({
    required this.id,
    required this.completion,
    required this.cancel,
  });
  final String id;
  final Future<Map<String, dynamic>> completion;

  /// Returns false if a newer/manual run has taken over.
  final bool Function() cancel;
}

/// Quotes and Studio's confirmation policy belong to one Pi conversation.
/// No model-supplied authorization flag is consulted.
class NaiAgentGenerationTools {
  NaiAgentGenerationTools({
    required this.readInput,
    required this.approve,
    required this.backup,
    required this.start,
    required this.isAlive,
    this.refreshBalance,
    this.autoApprove,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;
  final NaiAgentGenerationInput Function(Map<String, dynamic>) readInput;
  final Future<bool> Function(
    NaiAgentGenerationQuote,
    NaiAgentCancellation,
    void Function(),
  )
  approve;
  final Future<String> Function(NaiAgentGenerationInput) backup;
  final NaiAgentGenerationRun? Function(NaiAgentGenerationInput) start;
  final bool Function() isAlive;
  final Future<void> Function()? refreshBalance;
  final bool Function(int totalAnlas)? autoApprove;
  final DateTime Function() clock;
  final _quotes = <String, NaiAgentGenerationQuote>{};
  NaiAgentGenerationRun? _active;
  String? _lastRunId;
  String? get activeId => _active?.id;

  NaiAgentGenerationQuote _prepareQuote(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) {
    token.check();
    if (!isAlive()) {
      throw const NaiAgentToolError('closed', 'Studio owner closed');
    }
    final requests = params['requests'], size = params['images_per_request'];
    if (requests is int && requests > 1) {
      throw const NaiAgentToolError(
        'single_request_only',
        'Only one request per Studio confirmation is allowed.',
      );
    }
    if ((requests != null &&
            (requests is! int || requests < 1 || requests != 1)) ||
        (size != null && (size is! int || size < 1 || size > 6))) {
      throw const NaiAgentToolError(
        'invalid_batch',
        'Use one request and 1 to 6 images within the current size limit',
      );
    }
    return NaiAgentGenerationQuote(
      id: const Uuid().v4(),
      input: readInput(params),
      params: Map.unmodifiable(params),
      expiresAt: clock().add(const Duration(minutes: 5)),
    );
  }

  Future<Map<String, dynamic>> prepare(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    final quote = await _prepareFreshQuote(params, token);
    _quotes.removeWhere(
      (_, quote) => !quote.expiresAt.isAfter(clock()) && !quote.reserved,
    );
    if (_quotes.length >= 20) {
      final disposable = _quotes.values.where((q) => !q.reserved).firstOrNull;
      if (disposable == null) {
        throw const NaiAgentToolError(
          'quote_busy',
          'Generation requests are already pending',
        );
      }
      _quotes.remove(disposable.id);
    }
    _quotes[quote.id] = quote;
    return naiAgentTextResult({
      'quote': quote.toJson(
        automatic: autoApprove?.call(quote.input.estimate) == true,
      ),
    });
  }

  Future<NaiAgentGenerationQuote> _prepareFreshQuote(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    final quote = _prepareQuote(params, token);
    final refresh = refreshBalance;
    if (quote.input.blockedReason != 'insufficient_balance' ||
        refresh == null) {
      return quote;
    }
    await refresh();
    return _prepareQuote(params, token);
  }

  Future<Map<String, dynamic>> run(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    token.check();
    final quote = _quotes[params['quote_id']];
    if (quote == null) {
      throw const NaiAgentToolError(
        'quote_missing',
        'Prepare a new generation quote in this chat',
      );
    }
    return _run(quote, token);
  }

  Future<Map<String, dynamic>> _run(
    NaiAgentGenerationQuote quote,
    NaiAgentCancellation token, {
    bool userButton = false,
  }) async {
    if (quote.reserved) {
      throw const NaiAgentToolError(
        'quote_in_use',
        'This quote is already waiting or running',
      );
    }
    NaiAgentGenerationInput readCurrent() {
      token.check();
      if (!isAlive()) {
        throw const NaiAgentToolError('closed', 'Studio owner closed');
      }
      if (!quote.expiresAt.isAfter(clock())) {
        throw const NaiAgentToolError('quote_expired', 'Prepare a fresh quote');
      }
      return readInput(quote.params);
    }

    void validate(NaiAgentGenerationInput current) {
      if (!quote.input.sameRequest(current)) {
        throw const NaiAgentToolError(
          'quote_changed',
          'Draft, account, references or price changed; prepare again',
        );
      }
      if (current.blockedReason != null) {
        throw NaiAgentToolError(
          current.blockedReason!,
          'Generation is not ready: ${current.blockedReason}',
        );
      }
    }

    var balanceChecked =
        userButton && quote.input.blockedReason == 'insufficient_balance';
    final refresh = refreshBalance;
    bool needsBalanceCheck(NaiAgentGenerationInput input) =>
        !balanceChecked &&
        refresh != null &&
        input.blockedReason == 'insufficient_balance';
    Future<void>? check() {
      final current = readCurrent();
      if (needsBalanceCheck(current)) {
        balanceChecked = true;
        return refresh!().then((_) => validate(readCurrent()));
      }
      validate(current);
      return null;
    }

    quote.reserved = true;
    try {
      final initialCheck = check();
      if (initialCheck != null) await initialCheck;
      if (!userButton) {
        quote.autoApproved = autoApprove?.call(quote.input.estimate) == true;
        final accepted =
            quote.autoApproved ||
            await approve(quote, token, () {
              final current = readCurrent();
              if (!needsBalanceCheck(current)) validate(current);
            });
        if (!accepted) {
          _quotes.remove(quote.id);
          return naiAgentTextResult({
            'status': 'cancelled',
            'quote_id': quote.id,
          });
        }
        final approvedCheck = check();
        if (approvedCheck != null) await approvedCheck;
      }
      final path = await backup(quote.input);
      final submissionCheck = check();
      if (submissionCheck != null) {
        await submissionCheck;
        validate(readCurrent());
      }
      final job = start(quote.input);
      if (job == null) {
        throw const NaiAgentToolError(
          'not_started',
          'Studio rejected this start; no generation was admitted',
        );
      }
      _quotes.remove(quote.id); // Once admitted, never replay, even on failure.
      _active = job;
      _lastRunId = job.id;
      token.whenCancelled.then((_) {
        if (identical(_active, job)) job.cancel();
      });
      try {
        final completion = job.completion;
        final progress = token.recordProgress?.call({
          'run_id': job.id,
          'quote_id': quote.id,
          'backup_created': true,
        });
        final result = await completion.whenComplete(() async {
          await progress;
        });
        return naiAgentTextResult({
          ...result,
          'run_id': job.id,
          'quote_id': quote.id,
          'backup_path': path,
          'estimated_anlas': quote.input.estimate,
          'balance_before_anlas': quote.input.balance,
          'actual_anlas': null,
          'authorization': {
            'source': quote.autoApproved ? 'full_access_policy' : 'user_button',
            'quote_id': quote.id,
          },
        });
      } finally {
        if (identical(_active, job)) _active = null;
      }
    } catch (_) {
      if (token.isCancelled) _quotes.remove(quote.id);
      rethrow;
    } finally {
      quote.reserved = false;
    }
  }

  /// Only the human prompt-set card action calls this Dart entry point. That
  /// click authorizes one image, not a reusable approval for a model tool.
  /// Keep its fresh quote out of _quotes, including on backup/admission failure.
  /// All readiness, backup, rechecks, native ownership and collection stay in
  /// the shared pipeline. No model parameter can select this authorization.
  Future<Map<String, dynamic>> requestUserGeneration(
    NaiAgentCancellation token, {
    ({int estimate, String? accountId, String endpoint, String draftVersion})?
    expected,
  }) async {
    final quote = await _prepareFreshQuote({
      'requests': 1,
      'images_per_request': 1,
    }, token);
    final input = quote.input;
    if (expected != null &&
        (input.estimate != expected.estimate ||
            input.accountId != expected.accountId ||
            input.endpoint != expected.endpoint ||
            input.draftVersion != expected.draftVersion)) {
      throw const NaiAgentToolError(
        'quote_changed',
        'Review the refreshed card before generating',
      );
    }
    return _run(quote, token, userButton: true);
  }

  Future<Map<String, dynamic>> cancel(
    Map<String, dynamic> params,
    NaiAgentCancellation token,
  ) async {
    token.check();
    final id = params['run_id'];
    if (id != null && id != _active?.id && id != _lastRunId) {
      throw const NaiAgentToolError(
        'run_not_owned',
        'This chat does not own the requested generation',
      );
    }
    final active = _active;
    return naiAgentTextResult({
      'run_id': active?.id ?? _lastRunId,
      'status': active == null
          ? 'already_finished'
          : active.cancel()
          ? 'cancelling'
          : 'already_finished',
    });
  }
}
