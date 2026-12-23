import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../krita/bridge_draft_guard.dart';
import '../utils/nai_resolution_adapter.dart';
import '../network/prompt_image_upload.dart';
import 'agent_tool.dart';
import 'generation_validation.dart';
import 'studio_result.dart';
import 'studio_operations.dart';
import 'tool_catalog.dart';
import 'attachment_image.dart';
import 'vision_access.dart';

class NaiAgentImage {
  const NaiAgentImage({required this.id, required this.bytes, this.metadata});
  final String id;
  final Uint8List bytes;
  final Map<String, dynamic>? metadata;
}

/// Thin business adapter: state, writer and backup are the existing Studio paths.
class NaiAgentStudioTools {
  NaiAgentStudioTools({
    required this.workspaceDirectory,
    required this.readDraft,
    required this.readSummary,
    required this.isGenerating,
    required this.backupDraft,
    required this.writeDraft,
    required this.readImage,
    required this.allowsImages,
    this.visionAccess = const NaiAgentVisionAccess(),
    this.loadImageById,
    this.pageStore,
    this.operations,
    this.referenceState,
    this.legacyImageChannel,
    this.domainTools = const {},
    this.isAlive = _alive,
  });
  final Directory workspaceDirectory;
  final StudioResultPages Function(NaiAgentCancellation)? pageStore;
  final _localPages = StudioResultPages();
  final StudioOperations? operations;
  final Map<String, dynamic> Function()? referenceState;
  final BridgeDraftSnapshot Function() readDraft;
  final Map<String, dynamic> Function(BridgeDraftSnapshot) readSummary;
  final bool Function() isGenerating, isAlive;
  final Future<String> Function(BridgeDraftSnapshot) backupDraft;
  final List<String> Function(Map<String, dynamic>) writeDraft;
  final NaiAgentImage? Function(String) readImage;
  final Future<NaiAgentImage?> Function(
    String,
    NaiAgentCancellation, {
    bool preview,
  })?
  loadImageById;
  final String? Function(Map<String, dynamic>)? legacyImageChannel;
  final bool allowsImages;
  final NaiAgentVisionAccess visionAccess;
  final Map<
    String,
    Future<Map<String, dynamic>> Function(
      Map<String, dynamic>,
      NaiAgentCancellation,
    )
  >
  domainTools;
  List<String> get domainToolNames => domainTools.keys.toList(growable: false);
  static bool _alive() => true;

  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation, {
    Iterable<String>? enabledDomainTools,
  }) async {
    cancellation.check();
    final originalName = name;
    name = canonicalStudioTool(name, params['action']);
    if (name == 'image_tool' && !domainTools.containsKey(name)) {
      name = legacyImageChannel?.call(params) ?? '';
      if (name.isEmpty) {
        throw const NaiAgentToolError(
          'not_owned',
          'No matching image task belongs to this chat.',
        );
      }
    }
    if (name == 'explore_manage' || name == 'explore_task') {
      throw const NaiAgentToolError(
        'retired_tool',
        'Style exploration is available in Studio only.',
      );
    }
    if (!const {
          'image_read',
          'prompt_update',
          'studio_context',
        }.contains(name) &&
        (!domainTools.containsKey(name) ||
            enabledDomainTools != null && !enabledDomainTools.contains(name))) {
      throw const NaiAgentToolError(
        'unknown_tool',
        'Studio tool is unavailable in this session.',
      );
    }
    if (studioSplitActions[name] case final allowed?) {
      if (!allowed.contains(params['action'])) {
        throw NaiAgentToolError(
          originalName == 'image_tool'
              ? 'invalid_image_tool'
              : 'invalid_action',
          'Unsupported action for $name.',
        );
      }
    }
    final pages = pageStore?.call(cancellation) ?? _localPages;
    Future<Map<String, dynamic>> dispatch() async {
      try {
        return await _dispatch(name, params, cancellation, pages);
      } on NaiAgentToolError catch (error) {
        final expected = switch (error.code) {
          'draft_conflict' when name != 'prompt_update' && name != 'snapshot' =>
            'expected_draft_version',
          'revision_conflict' => 'expected_revision',
          'entry_conflict'
              when {'apply', 'update', 'delete'}.contains(params['action']) =>
            'expected_entry_version',
          'block_conflict' => 'expected_version',
          'library_conflict' => 'expected_library_version',
          'category_conflict' => 'expected_category_version',
          _ => null,
        };
        if (expected == null ||
            params.containsKey(expected) ||
            error.details.containsKey('missing_fields')) {
          rethrow;
        }
        throw NaiAgentToolError(error.code, error.message, {
          ...error.details,
          'resource': name,
          'missing_fields': [expected],
        });
      }
    }

    final raw =
        await (operations?.execute(name, params, cancellation, dispatch) ??
            dispatch());
    return studioReply(name, params, raw, pages);
  }

  Future<Map<String, dynamic>> _dispatch(
    String name,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
    StudioResultPages pages,
  ) async {
    switch (name) {
      case 'studio_context':
        final scope = params['scope'] ?? 'summary';
        if (scope == 'continuation' && !params.containsKey('fields')) {
          return pages.read(params['cursor']);
        }
        final requested = params['fields'];
        if (params.containsKey('cursor') ||
            !{'summary', 'draft'}.contains(scope)) {
          throw const NaiAgentToolError(
            'invalid_scope',
            'Use summary, draft or continuation with a cursor.',
          );
        }
        if (params.containsKey('fields') &&
            (scope != 'draft' ||
                requested is! List ||
                requested.isEmpty ||
                requested.any((key) => key is! String))) {
          throw const NaiAgentToolError(
            'invalid_fields',
            'Use fields with scope=draft and one or more editable fields.',
          );
        }
        final related = cancellation.resuming
            ? await operations?.related(cancellation)
            : null;
        cancellation.check();
        final draft = readDraft();
        final selected = requested is List
            ? requested.cast<String>().map(BridgeDraftSnapshot.fieldFor).toSet()
            : null;
        if (selected != null) {
          if (selected.contains('model')) selected.add('sampler');
          if (!selected.every(draft.fieldVersions.containsKey)) {
            throw const NaiAgentToolError(
              'invalid_fields',
              'Unknown draft field.',
            );
          }
        }
        Map select(Map values) => selected == null
            ? values
            : {
                for (final key in selected)
                  if (values.containsKey(key)) key: values[key],
              };
        return naiAgentTextResult({
          ...readSummary(draft),
          if (related?.isNotEmpty == true) 'original_operations': related,
          if (scope == 'draft')
            'draft': {
              'fields': select(draft.fields),
              'field_versions': select(draft.fieldVersions),
              'documents': select(draft.documents),
              'draft_version': draft.acknowledgementVersion,
            },
        });
      case 'prompt_update':
        return _update(params, cancellation);
      case 'image_read':
        return _image(params, cancellation);
      default:
        final domain = domainTools[name];
        if (domain != null) {
          if (params.containsKey('for_action') &&
              name.startsWith('reference_')) {
            final clean = Map.of(params);
            final next = clean.remove('for_action');
            final guide = _referenceGuide(name, clean, next);
            final result = await domain(clean, cancellation);
            cancellation.check();
            if (name == 'reference_library' &&
                {'apply', 'save'}.contains(guide['action'])) {
              final state = referenceState?.call();
              guide['expected_draft_version'] =
                  state?['draft_version'] ?? readDraft().acknowledgementVersion;
              final precise = clean['kind'] == 'precise';
              if (state != null) {
                guide['current_count'] =
                    (state[precise ? 'precise' : 'vibes'] as List).length;
                guide['model'] = state['model'];
                guide['supported'] =
                    state[precise ? 'supports_precise' : 'supports_vibe'];
              }
              final details = result['details'] as Map;
              if (guide['action'] == 'apply' &&
                  details['entry_version'] != null) {
                guide['expected_entry_version'] = details['entry_version'];
                if (clean['id'] != null) guide['id'] = clean['id'];
              }
            }
            return naiAgentTextResult({
              ...result['details'] as Map<String, dynamic>,
              'action_help': guide,
            });
          }
          return domain(params, cancellation);
        }
        throw const NaiAgentToolError('unknown_tool', 'Unknown Studio tool');
    }
  }

  Future<Map<String, dynamic>> _update(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    final include = params['include'];
    if (params.containsKey('include') &&
        (include is! List || include.any((key) => key != 'draft'))) {
      throw const NaiAgentToolError(
        'invalid_include',
        'Only draft can be included.',
      );
    }
    if (params['changes'] is Map && !params.containsKey('expected')) {
      throw const NaiAgentToolError(
        'missing_expected_version',
        'Supply the field versions from studio_context.',
        {
          'missing_fields': ['expected'],
          'resource': 'draft',
        },
      );
    }
    if (params['changes'] is! Map || params['expected'] is! Map) {
      throw const NaiAgentToolError(
        'invalid_patch',
        'Expected changes and field versions',
      );
    }
    final changes = Map<String, dynamic>.from(params['changes'] as Map);
    final expected = Map<String, dynamic>.from(params['expected'] as Map);
    if (changes.isEmpty) {
      throw const NaiAgentToolError('invalid_patch', 'Empty draft patch');
    }
    final affected = {
      ...changes.keys.map(BridgeDraftSnapshot.fieldFor),
      if (changes.containsKey('model')) 'sampler',
    };
    void check(BridgeDraftSnapshot draft) {
      cancellation.check();
      if (!isAlive()) {
        throw const NaiAgentToolError('closed', 'Studio binding closed');
      }
      if (isGenerating()) {
        throw const NaiAgentToolError(
          'busy',
          'Generation is active; draft was not changed',
        );
      }
      validateAgentPatch(changes, current: draft.fields);
      if (!draft.matches(changes, expected)) {
        final missing = affected
            .where((key) => !expected.containsKey(key))
            .toList();
        throw NaiAgentToolError(
          'draft_conflict',
          missing.isEmpty
              ? 'The draft changed. Review current values before editing.'
              : 'Include versions of all affected fields.',
          {
            'resource': 'draft',
            if (missing.isNotEmpty) 'missing_fields': missing,
            if (missing.isEmpty)
              'conflict_fields': affected
                  .where((key) => expected[key] != draft.fieldVersions[key])
                  .toList(),
          },
        );
      }
      _checkPillPatch(draft, changes);
    }

    final before = readDraft();
    check(before);
    final backup = await backupDraft(before);
    // All checks are repeated after IO. Keep comparison and writer synchronous.
    final current = readDraft();
    try {
      check(current);
    } on NaiAgentToolError catch (e) {
      throw NaiAgentToolError(e.code, e.message, {
        ...e.details,
        'backup_created': true,
        'draft_written': false,
      });
    }
    final List<String> applied;
    try {
      applied = writeDraft(changes);
    } catch (_) {
      final after = readDraft();
      final written =
          current.acknowledgementVersion != after.acknowledgementVersion;
      throw NaiAgentToolError(
        'draft_write_failed',
        'Check current fields before editing again.',
        {
          'outcome': written ? 'partial' : 'failed',
          'backup_created': true,
          'draft_written': written,
        },
      );
    }
    final actual = readDraft();
    final changed = actual.fieldVersions.keys
        .where((key) => actual.fieldVersions[key] != current.fieldVersions[key])
        .toList();
    final report = {...affected, ...changed};
    final constraints = readSummary(actual)['model_constraints'];
    return naiAgentTextResult({
      'applied': applied,
      'changed_fields': changed,
      'fields': {for (final key in report) key: actual.fields[key]},
      'field_versions': {
        for (final key in report) key: actual.fieldVersions[key],
      },
      'draft_version': actual.acknowledgementVersion,
      if (constraints != null) 'model_constraints': constraints,
      'backup_path': backup,
      'draft': {
        ...actual.toJson(),
        'draft_version': actual.acknowledgementVersion,
      },
    });
  }

  // The native writer accepts projections, not marker-bearing documents. It
  // preserves an equivalent projection but rebuilds any changed lane as plain
  // text, even when the caller retained marker characters. Reject such writes
  // before backup rather than silently discarding instance metadata.
  static void _checkPillPatch(
    BridgeDraftSnapshot draft,
    Map<String, dynamic> changes,
  ) {
    void lane(Object? raw, Object? value, Object? projection, String scope) {
      if (raw is Map &&
          ((raw['instances'] is Map && (raw['instances'] as Map).isNotEmpty) ||
              (raw['sections'] is List &&
                  (raw['sections'] as List).isNotEmpty)) &&
          value != projection) {
        throw NaiAgentToolError(
          'pill_conflict',
          'prompt_update would discard instances or sections in $scope; use block_manage',
        );
      }
    }

    for (final key in ['prompt', 'negative_prompt']) {
      if (changes.containsKey(key)) {
        lane(draft.documents[key], changes[key], draft.fields[key], key);
      }
    }
    if (!changes.containsKey('characters') &&
        changes['clear_characters'] != true) {
      return;
    }
    final characters = draft.documents['characters'];
    if (characters is! Map || characters['lanes'] is! Map) return;
    final old = draft.fields['characters'] as List? ?? [];
    final next = changes.containsKey('characters')
        ? changes['characters'] as List
        : const [];
    for (var index = 0; index < old.length; index++) {
      final previous = old[index] as Map;
      final id = previous['id'];
      // The native writer creates a new identity when no ID is supplied.
      Map? replacement;
      for (var i = 0; i < next.length; i++) {
        final candidate = next[i] as Map;
        if (candidate['id'] == id) {
          replacement = candidate;
          break;
        }
      }
      final documents = (characters['lanes'] as Map)[id];
      if (documents is! Map) continue;
      lane(
        documents['positive'],
        replacement?['prompt'],
        previous['prompt'],
        'char:$id:pos',
      );
      lane(
        documents['negative'],
        replacement == null ? null : replacement['uc'] ?? '',
        previous['uc'] ?? '',
        'char:$id:neg',
      );
    }
  }

  Future<Map<String, dynamic>> _image(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    final legacy = params['metadata_only'];
    final mode = params['mode'] ?? (legacy == true ? 'metadata' : 'visual');
    if ((params.containsKey('metadata_only') &&
            (legacy is! bool || params.containsKey('mode'))) ||
        !const {'visual', 'metadata', 'both'}.contains(mode)) {
      throw const NaiAgentToolError(
        'invalid_image_mode',
        'Choose visual, metadata or both. Do not mix mode and metadata_only.',
      );
    }
    final metadataOnly = mode == 'metadata';
    if (!allowsImages && !metadataOnly) {
      throw NaiAgentToolError(
        'vision_unavailable',
        visionAccess.unavailableMessage,
      );
    }
    final image = await loadImage(params, cancellation, preview: !metadataOnly);
    final size = NaiResolutionAdapter.readImageSize(image.bytes)!;
    final mime = _mime(image.bytes)!;
    final metadata = mode == 'visual'
        ? null
        : image.metadata ?? readNaiAttachmentMetadata(image.bytes);
    final originalInfo = {
      'image_id': image.id,
      'width': size.$1,
      'height': size.$2,
      'source_bytes': image.bytes.length,
      'source_mime': mime,
      'metadata': metadata,
    };
    if (metadataOnly) return naiAgentTextResult(originalInfo);
    final Uint8List visual;
    try {
      visual = await agentAttachmentVisualBytes(image.bytes, mime);
    } on AgentImageInputException {
      throw const NaiAgentToolError(
        'visual_copy_failed',
        'Unable to prepare a clean visual copy. No original was sent.',
      );
    }
    final optimized = await optimizePromptAssistantImagePartForUpload(
      PromptAssistantImagePart(bytes: visual, mimeType: 'image/png'),
    );
    cancellation.check();
    if (!isAlive()) {
      throw const NaiAgentToolError('closed', 'Studio binding closed');
    }
    if (optimized.bytes.length > promptAssistantImageUploadMaxBytes) {
      throw const NaiAgentToolError(
        'image_too_large',
        'Image could not fit the model upload limit',
      );
    }
    final info = {
      'image_id': image.id,
      'width': size.$1,
      'height': size.$2,
      'source_bytes': image.bytes.length,
      'source_mime': mime,
      'sent_bytes': optimized.bytes.length,
      'sent_mime': optimized.mimeType,
      if (mode == 'both') 'metadata': metadata,
    };
    return {
      'content': [
        {'type': 'text', 'text': jsonEncode(info)},
        {
          'type': 'image',
          'mimeType': optimized.mimeType,
          'data': base64Encode(optimized.bytes),
        },
      ],
      'details': info,
    };
  }

  /// Original, frozen bytes for domain tools. Vision upload optimization is
  /// deliberately separate, so reference/source setup never uses a thumbnail.
  Future<NaiAgentImage> loadImage(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation, {
    bool preview = false,
  }) async {
    cancellation.check();
    if (!isAlive()) {
      throw const NaiAgentToolError('closed', 'Studio binding closed');
    }
    final imageId = params['image_id'], path = params['path'];
    if ((imageId == null) == (path == null) ||
        (imageId != null && (imageId is! String || imageId.isEmpty)) ||
        (path != null && (path is! String || path.isEmpty))) {
      throw const NaiAgentToolError(
        'invalid_image',
        'Provide one image_id or workspace-relative path',
      );
    }
    NaiAgentImage image;
    if (imageId is String) {
      if (imageId.startsWith('explore:')) {
        throw const NaiAgentToolError(
          'retired_image_source',
          'Use the library ID of a saved image.',
        );
      }
      final selected =
          readImage(imageId) ??
          await loadImageById?.call(imageId, cancellation, preview: preview);
      if (selected == null) {
        throw const NaiAgentToolError(
          'image_missing',
          'Image is no longer available',
        );
      }
      // Freeze identity and bytes before asynchronous processing or selection changes.
      image = NaiAgentImage(
        id: selected.id,
        bytes: Uint8List.fromList(selected.bytes),
        metadata: selected.metadata,
      );
    } else {
      final relative = path as String;
      if (p.isAbsolute(relative)) {
        throw const NaiAgentToolError(
          'path_outside_workspace',
          'Expected workspace-relative path',
        );
      }
      final root = await workspaceDirectory.resolveSymbolicLinks();
      final file = File(p.join(root, relative));
      final resolved = await file.resolveSymbolicLinks();
      if (!p.isWithin(root, resolved)) {
        throw const NaiAgentToolError(
          'path_outside_workspace',
          'Image path leaves this workspace',
        );
      }
      if (await File(resolved).length() > 64 * 1024 * 1024) {
        throw const NaiAgentToolError(
          'image_too_large',
          'Image exceeds 64 MiB',
        );
      }
      image = NaiAgentImage(
        id: relative,
        bytes: await File(resolved).readAsBytes(),
      );
    }
    cancellation.check();
    if (!isAlive()) {
      throw const NaiAgentToolError('closed', 'Studio binding closed');
    }
    if (image.bytes.length > 64 * 1024 * 1024) {
      throw const NaiAgentToolError('image_too_large', 'Image exceeds 64 MiB');
    }
    final size = NaiResolutionAdapter.readImageSize(image.bytes);
    final mime = _mime(image.bytes);
    if (size == null || mime == null) {
      throw const NaiAgentToolError(
        'invalid_image',
        'Unsupported or invalid image',
      );
    }
    if (size.$1 * size.$2 > 64000000) {
      throw const NaiAgentToolError(
        'image_too_large',
        'Image exceeds 64 million pixels',
      );
    }
    return image;
  }

  static String? _mime(Uint8List bytes) {
    if (agentImageMime(bytes) == 'image/bmp') return 'image/bmp';
    if (bytes.length < 12) return null;
    if (bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71) {
      return 'image/png';
    }
    if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) {
      return 'image/jpeg';
    }
    final header = ascii.decode(bytes.take(12).toList(), allowInvalid: true);
    if (header.startsWith('RIFF') && header.endsWith('WEBP')) {
      return 'image/webp';
    }
    if (header.startsWith('GIF87a') || header.startsWith('GIF89a')) {
      return 'image/gif';
    }
    return null;
  }
}

Map<String, dynamic> _referenceGuide(String tool, Map params, Object? next) {
  const current = {
    'set_source':
        'image_id|path, use_image_size?, strength?, noise?; replaces source and clears mask',
    'clear_source': 'clears source and mask',
    'set_mask': 'image_id|path, focus_region?; match source size',
    'clear_mask': 'current mask only',
    'add_precise':
        'image_id|path, type?, strength?, fidelity?, prefer_same_outfit?; defaults to character',
    'update_precise':
        'index, type?, strength?, fidelity?, enabled?, prefer_same_outfit?',
    'remove_precise': 'index',
    'clear_precise': 'all precise references',
    'add_vibe': 'image_id|path, name?, strength?, info_extracted?',
    'update_vibe': 'index, strength?, info_extracted?, enabled?',
    'remove_vibe': 'index',
    'clear_vibes': 'all Vibes',
  };
  const library = {
    'apply':
        'id + expected_entry_version or path, expected_draft_version, child_index?; appends all unless selecting a child',
    'save':
        'index, expected_draft_version, name?; copies current reference into library',
    'import': 'path|image_id, name?; plain precise images default to character',
    'export': 'id|path, child_index?, name?',
    'update': 'id, expected_entry_version, changes, child_index?',
    'delete': 'id, expected_entry_version',
    'category_create': 'expected_category_version, changes',
    'category_update': 'id, expected_category_version, changes',
    'category_delete': 'id, expected_category_version, move_entries_to_parent?',
  };
  final isDraft = tool == 'reference_manage';
  final reads = isDraft
      ? const {'list'}
      : const {'read', 'query', 'categories'};
  final action = next is String
      ? next.startsWith('$tool.')
            ? next.substring(tool.length + 1)
            : next
      : '';
  final help = (isDraft ? current : library)[action];
  if (!reads.contains(params['action'] ?? (isDraft ? 'list' : 'query')) ||
      help == null ||
      action.startsWith('category_') && params['kind'] == 'precise') {
    throw const NaiAgentToolError(
      'invalid_for_action',
      'Specify a supported next action on a reference read.',
    );
  }
  return {
    'tool': tool,
    'action': action,
    'inputs': isDraft ? 'expected_draft_version, $help' : help,
    if (!isDraft && help.contains('entry_version'))
      'version_source': 'reference_library.read',
    if (!isDraft && action.startsWith('category_'))
      'version_source': 'reference_library.categories',
  };
}
