import 'dart:convert';
import '../constants/api_constants.dart';
import '../utils/prompt_block_thumbnails.dart';
import 'package:crypto/crypto.dart';
import '../../data/models/prompt_block/prompt_block.dart';
import '../../data/models/prompt_block/prompt_block_folder.dart';
import '../../data/models/prompt_block/prompt_block_collection.dart';
import '../../data/repositories/prompt_block_repository.dart';
import '../krita/bridge_draft_guard.dart';
import 'agent_tool.dart';
import 'block_organization_tools.dart';
import 'studio_tools.dart';

String naiAgentBlockVersion(PromptBlock value) {
  final data = value.toJson()
    ..remove('useCount')
    ..remove('updatedAt');
  return sha256.convert(utf8.encode(jsonEncode(data))).toString();
}

const naiAgentBlockEditableFields = {
  'title',
  'content',
  'negativeContent',
  'atoms',
  'negativeAtoms',
  'folderId',
  'color',
  'appearance',
  'iconName',
  'tags',
  'generationSettings',
  'isFavorite',
  'readingTranslationZh',
  'readingTranslationMarks',
  'readingTranslationLanguageCode',
  'readingTranslationEdited',
  'readingTranslationNeedsReview',
  'sortOrder',
  'thumbnail',
  'thumbnailOffsetX',
  'thumbnailOffsetY',
  'thumbnailScale',
  'appendThumbnails',
};

typedef _BlockThumbnailInput = ({
  Map<String, dynamic> source,
  double offsetX,
  double offsetY,
  double scale,
});

double _thumbnailFraming(Object? value, String key, {bool scale = false}) {
  final min = scale ? 1 : -1;
  final max = scale ? 3 : 1;
  if (value is! num || !value.isFinite || value < min || value > max) {
    throw NaiAgentToolError(
      'invalid_changes',
      '$key must be between $min and $max',
    );
  }
  return value.toDouble();
}

_BlockThumbnailInput _readAppendedThumbnail(Object? raw) {
  const fields = {'image_id', 'path', 'offsetX', 'offsetY', 'scale'};
  if (raw is! Map || raw.keys.any((key) => !fields.contains(key))) {
    throw const NaiAgentToolError(
      'invalid_changes',
      'appendThumbnails entries expect an image_id or path and optional offsetX, offsetY and scale',
    );
  }
  return (
    source: {'image_id': raw['image_id'], 'path': raw['path']},
    offsetX: raw.containsKey('offsetX')
        ? _thumbnailFraming(raw['offsetX'], 'offsetX')
        : 0.0,
    offsetY: raw.containsKey('offsetY')
        ? _thumbnailFraming(raw['offsetY'], 'offsetY')
        : 0.0,
    scale: raw.containsKey('scale')
        ? _thumbnailFraming(raw['scale'], 'scale', scale: true)
        : 1.0,
  );
}

Map<String, dynamic> validateNaiAgentBlockChanges(
  Object? raw, {
  bool create = false,
}) {
  if (raw is! Map || raw.isEmpty) {
    throw const NaiAgentToolError(
      'invalid_changes',
      'Provide block fields to change',
    );
  }
  final changes = Map<String, dynamic>.from(raw);
  if (changes.keys.any((key) => !naiAgentBlockEditableFields.contains(key))) {
    throw const NaiAgentToolError(
      'invalid_changes',
      'Unknown or read-only block field',
    );
  }
  if (changes.containsKey('thumbnail')) {
    final source = changes['thumbnail'];
    if (source != null) {
      if (source is! Map ||
          source.keys.any((key) => key != 'image_id' && key != 'path')) {
        throw const NaiAgentToolError(
          'invalid_changes',
          'thumbnail expects an image_id or workspace-relative path object, or null',
        );
      }
      changes['thumbnail'] = Map<String, dynamic>.from(source);
    }
    changes.putIfAbsent('thumbnailOffsetX', () => 0.0);
    changes.putIfAbsent('thumbnailOffsetY', () => 0.0);
    changes.putIfAbsent('thumbnailScale', () => 1.0);
  }
  for (final key in [
    'thumbnailOffsetX',
    'thumbnailOffsetY',
    'thumbnailScale',
  ]) {
    if (!changes.containsKey(key)) continue;
    changes[key] = _thumbnailFraming(
      changes[key],
      key,
      scale: key == 'thumbnailScale',
    );
  }
  if (changes.containsKey('appendThumbnails')) {
    final entries = changes['appendThumbnails'];
    if (entries is! List || entries.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_changes',
        'appendThumbnails expects a non-empty array of image sources',
      );
    }
    changes['appendThumbnails'] = entries.map(_readAppendedThumbnail).toList();
  }
  if (create &&
      (changes['title'] is! String || changes['content'] is! String)) {
    throw const NaiAgentToolError(
      'invalid_changes',
      'Creating a block requires title and content',
    );
  }
  for (final key in [
    'title',
    'content',
    'negativeContent',
    'appearance',
    'readingTranslationLanguageCode',
  ]) {
    if (!changes.containsKey(key)) continue;
    final value = changes[key];
    if (value is! String ||
        value.length > 100000 ||
        (key == 'title' && (value.trim().isEmpty || value.length > 200))) {
      throw NaiAgentToolError('invalid_changes', 'Invalid block field: $key');
    }
  }
  for (final key in ['folderId', 'iconName', 'readingTranslationZh']) {
    if (changes.containsKey(key) &&
        changes[key] != null &&
        changes[key] is! String) {
      throw NaiAgentToolError(
        'invalid_changes',
        'Expected string or null: $key',
      );
    }
  }
  if (changes.containsKey('color') &&
      (changes['color'] is! String ||
          !RegExp(
            r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
          ).hasMatch(changes['color'] as String))) {
    throw const NaiAgentToolError(
      'invalid_changes',
      'Expected RGB or ARGB hex color',
    );
  }
  for (final key in [
    'isFavorite',
    'readingTranslationEdited',
    'readingTranslationNeedsReview',
  ]) {
    if (changes.containsKey(key) && changes[key] is! bool) {
      throw NaiAgentToolError('invalid_changes', 'Expected boolean: $key');
    }
  }
  if (changes.containsKey('sortOrder') && changes['sortOrder'] is! int) {
    throw const NaiAgentToolError(
      'invalid_changes',
      'Expected integer sortOrder',
    );
  }
  for (final key in ['atoms', 'negativeAtoms']) {
    if (!changes.containsKey(key) || changes[key] == null) continue;
    final atoms = changes[key];
    if (atoms is! List ||
        atoms.length > 5000 ||
        atoms.any((e) => e is! String) ||
        atoms.cast<String>().fold<int>(0, (size, text) => size + text.length) >
            100000) {
      throw NaiAgentToolError(
        'invalid_changes',
        'Invalid explicit atom pool: $key',
      );
    }
  }
  // A text edit must not continue rolling an obsolete explicit atom pool.
  if (changes.containsKey('content') && !changes.containsKey('atoms')) {
    changes['atoms'] = null;
  }
  if (changes.containsKey('negativeContent') &&
      !changes.containsKey('negativeAtoms')) {
    changes['negativeAtoms'] = null;
  }
  if (changes['generationSettings'] != null) {
    final rawSettings = changes['generationSettings'];
    const mapping = {
      'model': 'model',
      'width': 'width',
      'height': 'height',
      'steps': 'steps',
      'scale': 'cfg_scale',
      'sampler': 'sampler',
      'noiseSchedule': 'noise_schedule',
      'cfgRescale': 'cfg_rescale',
      'qualityPreset': 'quality_preset',
      'ucPreset': 'uc_preset',
    };
    const customKeys = {'qualityCustomBlockId', 'ucCustomBlockId'};
    if (rawSettings is! Map ||
        rawSettings.keys.any(
          (k) => !mapping.containsKey(k) && !customKeys.contains(k),
        )) {
      throw const NaiAgentToolError(
        'invalid_changes',
        'Unknown block generation setting',
      );
    }
    for (final key in customKeys) {
      if (rawSettings[key] != null && rawSettings[key] is! String) {
        throw const NaiAgentToolError(
          'invalid_changes',
          'Custom preset must be a block ID',
        );
      }
    }
    if (rawSettings['ucPreset'] != null &&
        !UcPresetType.values
            .map(UcPresets.toApiValue)
            .contains(rawSettings['ucPreset'])) {
      throw const NaiAgentToolError('invalid_changes', 'Invalid UC preset');
    }
    try {
      validateBridgePatch({
        for (final e in rawSettings.entries)
          if (e.value != null && mapping.containsKey(e.key))
            mapping[e.key]!: e.value,
      });
    } on FormatException catch (error) {
      throw NaiAgentToolError('invalid_changes', error.message);
    }
  }
  // Model JSON decoders validate nested tag and translation structures before IO.
  try {
    PromptBlock.fromJson({
      ...PromptBlock.create(title: 'validation', content: '').toJson(),
      ...(Map<String, dynamic>.of(changes)
        ..remove('thumbnail')
        ..remove('appendThumbnails')),
    });
  } catch (error) {
    throw NaiAgentToolError(
      'invalid_changes',
      'Invalid nested block fields: ${error.runtimeType}',
    );
  }
  return changes;
}

Map<String, dynamic> naiAgentBlockResult(
  PromptBlock block, {
  bool full = false,
  bool includeText = false,
}) => {
  if (full)
    ...block.toJson()
  else ...{
    'id': block.id,
    'title': block.title,
    'folderId': block.folderId,
    'isFavorite': block.isFavorite,
    'isArchived': block.isArchived,
    'color': block.color,
    'appearance': block.appearance,
    if (includeText) ...{
      'content': block.content,
      'negativeContent': block.negativeContent,
    } else
      'content_preview': block.content.substring(
        0,
        block.content.length.clamp(0, 180),
      ),
    'content_length': block.content.length,
    'has_negative': block.negativeContent.isNotEmpty,
    'tags': block.tags.map((tag) => tag.toJson()).toList(),
  },
  'version': naiAgentBlockVersion(block),
};

const naiAgentBlockInstanceActions = {
  'text_replace',
  'insert',
  'instance_update',
  'instance_create',
  'instance_convert',
  'instance_unwrap',
  'instance_delete',
  'instance_promote',
};

/// The actual Hive repository, backup and editor binding are supplied by Studio.
class NaiAgentBlockTools {
  NaiAgentBlockTools({
    required this.readLibrary,
    required this.repository,
    required this.refresh,
    required this.readDraft,
    required this.backup,
    required this.isBusy,
    required this.isAlive,
    required this.editInstance,
    required this.validateInstance,
    required this.loadImage,
    this.afterDelete,
    this.promoteInstance,
  });
  final Future<PromptBlockLibraryData> Function() readLibrary;
  final PromptBlockRepository repository;
  final Future<void> Function() refresh;
  final BridgeDraftSnapshot Function() readDraft;
  final Future<String> Function(
    PromptBlockLibraryData,
    BridgeDraftSnapshot,
    PromptBlock?,
  )
  backup;
  final bool Function() isBusy, isAlive;
  final Map<String, dynamic> Function(Map<String, dynamic>, PromptBlock?)
  editInstance;
  final void Function(Map<String, dynamic>, PromptBlock?, BridgeDraftSnapshot)
  validateInstance;
  final Future<NaiAgentImage> Function(
    Map<String, dynamic>,
    NaiAgentCancellation,
  )
  loadImage;
  final Future<void> Function(PromptBlock)? afterDelete;
  final Future<Map<String, dynamic>> Function(
    Map<String, dynamic>,
    void Function(),
  )?
  promoteInstance;

  Future<Map<String, dynamic>> query(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    final library = await readLibrary();
    cancellation.check();
    final include = params['include'] ?? const [];
    if (include is! List ||
        include.any((key) => key != 'text') ||
        params['kind'] == 'tree' && include.isNotEmpty) {
      throw const NaiAgentToolError(
        'invalid_query',
        'Only include ["text"] on block lists or items',
      );
    }
    final action = params['for_action'];
    if (action != null &&
        (params['kind'] != 'tree' ||
            action is! String ||
            !(action.contains('.')
                ? action.startsWith('block_organize.') &&
                      action.split('.').length == 2
                : true) ||
            !naiAgentBlockOrganizationActions.contains(
              action.split('.').last,
            ))) {
      throw const NaiAgentToolError(
        'invalid_action',
        'Use kind=tree and a block_organize action',
      );
    }
    if (params['kind'] == 'tree') {
      final version = naiAgentBlockLibraryVersion(library);
      final selected = (action as String?)?.split('.').last;
      if (selected != null && selected.endsWith('_reorder')) {
        final isCollection = selected == 'collection_reorder';
        final parent = isCollection
            ? params['collection_id']
            : params['folder_id'];
        if ((isCollection
                ? params.containsKey('folder_id')
                : params.containsKey('collection_id')) ||
            parent != null &&
                (parent is! String ||
                    (isCollection
                        ? library.getCollection(parent)?.isFolder != true
                        : library.getFolder(parent) == null))) {
          throw const NaiAgentToolError(
            'invalid_parent',
            'Supply a valid parent folder_id or collection_id for this order',
          );
        }
        final (key, siblings) = switch (selected) {
          'folder_reorder' => (
            'folders',
            [
              for (final f in library.folders.childrenOf(parent as String?))
                {'id': f.id, 'name': f.name},
            ],
          ),
          'collection_reorder' => (
            'collections',
            [
              for (final f in library.collections.childrenOf(parent as String?))
                {'id': f.id, 'name': f.name},
            ],
          ),
          _ => (
            'blocks',
            [
              for (final f in library.blocks.childrenOf(parent as String?))
                {'id': f.id, 'title': f.title},
            ],
          ),
        };
        return naiAgentTextResult({
          'library_version': version,
          key: siblings,
          'usage': {
            'action': selected,
            'parent_id': parent,
            'ordered_ids': [for (final f in siblings) f['id']],
            'expected_library_version': version,
            'hint':
                'Current order. Submit every sibling exactly once, in the desired order.',
          },
        });
      }
      return naiAgentTextResult({
        'library_version': version,
        if (selected != null)
          'usage': {
            'action': selected,
            'expected_library_version': version,
            'required': switch (selected) {
              'collection_add' || 'collection_remove' => ['id', 'block_id'],
              'folder_create' || 'collection_create' => ['changes.name'],
              'folder_update' || 'collection_update' => ['id', 'changes'],
              'folder_move' || 'collection_move' => ['id', 'parent_id'],
              _ => ['id'],
            },
          },
        'folders': library.folders.map((e) => e.toJson()).toList(),
        'collections': library.collections.map((e) => e.toJson()).toList(),
      });
    }
    if (params['id'] case final String id) {
      final block = library.getBlock(id);
      final draft = readDraft();
      final lanes = <String, dynamic>{};
      for (final e in draft.documents.entries) {
        if (e.value is Map && (e.value as Map)['instances'] is Map) {
          lanes[e.key == 'prompt'
                  ? 'main'
                  : e.key == 'negative_prompt'
                  ? 'negative'
                  : e.key] =
              e.value;
        }
      }
      final characters = draft.documents['characters'];
      if (characters is Map && characters['lanes'] is Map) {
        for (final e in (characters['lanes'] as Map).entries) {
          if (e.value is Map) {
            lanes['char:${e.key}:pos'] = (e.value as Map)['positive'];
            lanes['char:${e.key}:neg'] = (e.value as Map)['negative'];
          }
        }
      }
      return naiAgentTextResult({
        'block': block == null ? null : naiAgentBlockResult(block, full: true),
        'instances': [
          for (final lane in lanes.entries)
            if (lane.value is Map && (lane.value as Map)['instances'] is Map)
              for (final e in ((lane.value as Map)['instances'] as Map).entries)
                if (e.value is Map && (e.value as Map)['blockId'] == id)
                  {
                    'scope': lane.key,
                    'marker': e.key,
                    ...Map<String, dynamic>.from(e.value as Map),
                  },
        ],
      });
    }
    final query = params['query'] ?? '',
        offset = params['offset'] ?? 0,
        limit = params['limit'] ?? 20;
    if (query is! String ||
        query.length > 200 ||
        offset is! int ||
        offset < 0 ||
        limit is! int ||
        limit < 1 ||
        limit > 100) {
      throw const NaiAgentToolError(
        'invalid_query',
        'Expected query and a page of 1 to 100 blocks',
      );
    }
    final collectionId = params['collection_id'];
    final collection = collectionId is String
        ? library.getCollection(collectionId)
        : null;
    if (collectionId != null && collection == null) {
      throw const NaiAgentToolError(
        'collection_missing',
        'Collection no longer exists',
      );
    }
    final text = query.toLowerCase();
    final blocks =
        library.blocks
            .where(
              (b) =>
                  (params['include_archived'] == true || !b.isArchived) &&
                  (!params.containsKey('folder_id') ||
                      b.folderId == params['folder_id']) &&
                  (params['favorites'] != true || b.isFavorite) &&
                  (collection == null || collection.blockIds.contains(b.id)) &&
                  (text.isEmpty ||
                      [
                        b.title,
                        b.content,
                        b.negativeContent,
                        ...b.tags.map((e) => e.name),
                      ].any((part) => part.toLowerCase().contains(text))),
            )
            .toList()
          ..sort((a, b) {
            final order = a.sortOrder.compareTo(b.sortOrder);
            return order != 0 ? order : a.id.compareTo(b.id);
          });
    return naiAgentTextResult({
      'blocks': blocks
          .skip(offset)
          .take(limit)
          .map(
            (b) =>
                naiAgentBlockResult(b, includeText: include.contains('text')),
          )
          .toList(),
      'total': blocks.length,
      'next_offset': offset + limit < blocks.length ? offset + limit : null,
    });
  }

  Future<Map<String, dynamic>> manage(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    final action = params['action'];
    if (naiAgentBlockOrganizationActions.contains(action)) {
      return manageOrganization(params, cancellation);
    }
    const actions = {
      'create',
      'update',
      'delete',
      ...naiAgentBlockInstanceActions,
    };
    final instanceAction = naiAgentBlockInstanceActions.contains(action);
    final promoting = action == 'instance_promote';
    if (!actions.contains(action)) {
      throw const NaiAgentToolError(
        'invalid_action',
        'Expected library or instance action from block_manage',
      );
    }
    final changes = action == 'create' || action == 'update'
        ? validateNaiAgentBlockChanges(
            params['changes'],
            create: action == 'create',
          )
        : null;
    final library = await readLibrary();
    final before = readDraft();
    final id = params['id'];
    final block = (action == 'insert' || !instanceAction) && id is String
        ? library.getBlock(id)
        : null;
    if (action != 'create' &&
        (!instanceAction || action == 'insert') &&
        block == null) {
      throw const NaiAgentToolError(
        'block_missing',
        'Read the block catalog again',
      );
    }
    final expected = params['expected_version'];
    final libraryVersion = promoting
        ? naiAgentBlockLibraryVersion(library)
        : null;
    void check([PromptBlock? actual]) {
      cancellation.check();
      if (!isAlive()) {
        throw const NaiAgentToolError('closed', 'Studio binding closed');
      }
      if (isBusy()) {
        throw const NaiAgentToolError(
          'busy',
          'Generation is active; blocks were not changed',
        );
      }
      if (readDraft().acknowledgementVersion != before.acknowledgementVersion) {
        throw const NaiAgentToolError(
          'draft_conflict',
          'Studio draft changed during this operation',
        );
      }
      if (block != null &&
          (actual == null || expected != naiAgentBlockVersion(actual))) {
        throw const NaiAgentToolError(
          'block_conflict',
          'Read block_query(id=...) again and supply its version',
        );
      }
      if (promoting &&
          (params['expected_library_version'] != libraryVersion ||
              naiAgentBlockLibraryVersion(repository.currentLibrary) !=
                  libraryVersion)) {
        throw const NaiAgentToolError(
          'library_conflict',
          'Read block_query(kind=tree) again before promoting',
        );
      }
      if (instanceAction &&
          params['expected_draft_version'] != before.acknowledgementVersion) {
        throw const NaiAgentToolError(
          'draft_conflict',
          'Read studio_context(scope=draft) again before editing an instance',
        );
      }
    }

    check(block);
    if (instanceAction) {
      validateInstance(params, block, before);
      final path = await backup(library, before, block);
      check(block);
      await refresh();
      final current = block == null
          ? null
          : (await readLibrary()).getBlock(block.id);
      check(current);
      final result = promoting
          ? await promoteInstance!(params, () => check(current))
          : editInstance(params, current);
      return naiAgentTextResult({
        ...result,
        'backup_path': path,
        'draft': readDraft().toJson(),
        'draft_version': readDraft().acknowledgementVersion,
      });
    }
    PromptBlock? actual;
    late final String path;
    final createdThumbnails = <String>[];
    var committed = false;

    Future<String> saveImage(Map<String, dynamic> source) async {
      final image = await loadImage(source, cancellation);
      final saved = await savePromptBlockThumbnail(image.bytes);
      createdThumbnails.add(saved);
      return saved;
    }

    try {
      final cover = changes?['thumbnail'] as Map<String, dynamic>?;
      if (cover != null) changes!['thumbnail'] = await saveImage(cover);
      final append =
          changes?.remove('appendThumbnails') as List<_BlockThumbnailInput>? ??
          const [];
      final newImages = <PromptBlockThumbnail>[
        for (final image in append)
          PromptBlockThumbnail(
            path: await saveImage(image.source),
            offsetX: image.offsetX,
            offsetY: image.offsetY,
            scale: image.scale,
          ),
      ];
      check(block);
      path = await backup(library, before, block);
      check(block);
      if (changes != null) {
        final base =
            block ??
            PromptBlock.create(
              title: changes['title'] as String,
              content: changes['content'] as String,
            );
        var value = PromptBlock.fromJson({
          ...base.toJson(),
          ...changes,
          if (changes.containsKey('thumbnail') && changes['thumbnail'] == null)
            'additionalThumbnails': const [],
        });
        if (newImages.isNotEmpty) {
          value = value.withThumbnails([...value.thumbnails, ...newImages]);
        }
        if (block != null) {
          actual = await repository.updateBlock(value, beforeWrite: check);
        } else {
          actual = await repository.createBlock(
            title: value.title,
            content: value.content,
            negativeContent: value.negativeContent,
            atoms: value.atoms,
            negativeAtoms: value.negativeAtoms,
            folderId: value.folderId,
            color: value.color,
            appearance: value.appearance,
            iconName: value.iconName,
            thumbnail: value.thumbnail,
            thumbnailOffsetX: value.thumbnailOffsetX,
            thumbnailOffsetY: value.thumbnailOffsetY,
            thumbnailScale: value.thumbnailScale,
            additionalThumbnails: value.additionalThumbnails,
            generationSettings: value.generationSettings,
            tags: value.tags,
            readingTranslationZh: value.readingTranslationZh,
            isFavorite: value.isFavorite,
            readingTranslationMarks: value.readingTranslationMarks,
            readingTranslationLanguageCode:
                value.readingTranslationLanguageCode,
            readingTranslationNeedsReview: value.readingTranslationNeedsReview,
            readingTranslationEdited: value.readingTranslationEdited,
            sortOrder: changes.containsKey('sortOrder')
                ? value.sortOrder
                : null,
            beforeWrite: () => check(),
          );
        }
      } else {
        await repository.deleteBlock(block!.id, beforeWrite: check);
        await afterDelete?.call(block);
      }
      committed = true;
    } finally {
      if (!committed) {
        for (final imagePath in createdThumbnails) {
          await deletePromptBlockThumbnail(imagePath);
        }
      }
    }
    if (action == 'update') {
      final used = {
        for (final other in repository.currentLibrary.blocks)
          for (final image in other.thumbnails) image.path,
      };
      for (final image in block!.thumbnails) {
        if (!used.contains(image.path)) {
          await deletePromptBlockThumbnail(image.path);
        }
      }
    }
    await refresh();
    final readBack = actual == null
        ? null
        : (await readLibrary()).getBlock(actual.id);
    return naiAgentTextResult({
      'action': action,
      'id': actual?.id ?? id,
      'block': readBack == null
          ? null
          : naiAgentBlockResult(readBack, full: true),
      'backup_path': path,
      'draft': readDraft().toJson(),
    });
  }
}
