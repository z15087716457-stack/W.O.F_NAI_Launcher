import 'package:path/path.dart' as p;

import '../../../core/utils/gallery_path_utils.dart';
import '../../ui/agent/agent_contract.dart';

class AgentGalleryRestore {
  const AgentGalleryRestore(this.id, this.arguments, this.details);
  final String id;
  final Map<String, dynamic> arguments, details;

  AgentGalleryAction? get action => switch (arguments['action'] ??
      details['action']) {
    'update'
        when (arguments['changes'] as Map?)?.containsKey('favorite') == true =>
      (arguments['changes'] as Map)['favorite'] == true
          ? AgentGalleryAction.favorite
          : AgentGalleryAction.unfavorite,
    'update' when (arguments['changes'] as Map?)?.containsKey('tags') == true =>
      AgentGalleryAction.tags,
    'delete' => AgentGalleryAction.delete,
    'restore' => AgentGalleryAction.restore,
    'move_file' => AgentGalleryAction.move,
    'copy_file' => AgentGalleryAction.copy,
    'collection_add' => AgentGalleryAction.collectionAdd,
    'collection_remove' => AgentGalleryAction.collectionRemove,
    'export' => AgentGalleryAction.export,
    _ => null,
  };

  List<String> get imageIds {
    // Pending copy indexing must not shrink the card count or lose thumbnails.
    if (action == AgentGalleryAction.copy && details['file_paths'] is Map) {
      return (details['file_paths'] as Map).keys.whereType<String>().toList();
    }
    return {
      if (details['image_ids'] is List)
        ...(details['image_ids'] as List).whereType<String>(),
      if (details['image_id'] is String) details['image_id'] as String,
      if (details['image_ids'] == null &&
          details['image_id'] == null &&
          arguments['image_ids'] is List)
        ...(arguments['image_ids'] as List).whereType<String>(),
      if (details['image_ids'] == null &&
          details['image_id'] == null &&
          arguments['image_id'] is String)
        arguments['image_id'] as String,
    }.toList();
  }

  String? get target {
    if (details['collection_name'] is String) {
      return details['collection_name'] as String;
    }
    if (action != AgentGalleryAction.move &&
        action != AgentGalleryAction.copy) {
      return null;
    }
    final path = arguments['target_folder'] ?? details['target_folder'];
    if (path is String) return p.basename(p.normalize(path));
    final file = details['file_path'];
    return file is String ? p.basename(p.dirname(file)) : null;
  }

  (AgentGalleryAction, String)? get batchKey {
    final operation = action;
    if (details['scope'] != 'library') return null;
    if (operation == AgentGalleryAction.delete ||
        operation == AgentGalleryAction.restore) {
      return (operation!, '');
    }
    if (operation == AgentGalleryAction.move ||
        operation == AgentGalleryAction.copy) {
      final destination =
          arguments['target_folder'] ??
          details['target_folder'] ??
          (details['file_path'] is String
              ? p.dirname(details['file_path'] as String)
              : null);
      if (destination is String) {
        return (operation!, galleryFilePathKey(p.normalize(destination)));
      }
    }
    return null;
  }

  Map<String, dynamic> keyedField(String field, String legacy) => {
    if (details[field] case final Map map)
      ...Map<String, dynamic>.from(map)
    else if (imageIds.length == 1 && details[legacy] != null)
      imageIds.single: details[legacy],
  };

  static AgentGalleryRestore join(List<AgentGalleryRestore> batch) {
    final first = batch.first;
    if (batch.length == 1) return first;
    final ids = {for (final change in batch) ...change.imageIds}.toList();
    Map<String, dynamic> gather(String field, String legacy) => {
      for (final change in batch) ...change.keyedField(field, legacy),
    };
    return AgentGalleryRestore('${first.id}/merged', first.arguments, {
      'scope': 'library',
      'action': first.arguments['action'] ?? first.details['action'],
      'target_folder':
          first.arguments['target_folder'] ??
          first.details['target_folder'] ??
          (first.details['file_path'] is String
              ? p.dirname(first.details['file_path'] as String)
              : null),
      'image_ids': ids,
      'image_versions': gather('image_versions', 'image_version'),
      'image_backups': gather('image_backups', 'backup'),
      'file_paths': gather('file_paths', 'file_path'),
      'source_paths': gather('source_paths', 'source_path'),
      'failures': [for (final change in batch) ...change.failures],
      'remaining_count': batch.fold<int>(0, (n, c) => n + c.remaining),
    });
  }

  List<String> get failures => [
    if (details['failures'] case final List values)
      ...values.whereType<String>(),
    if (details['failed_image_id'] case final String id)
      [id, if (details['error'] case final String code) code].join(' · '),
  ];

  int get remaining =>
      details['remaining_count'] as int? ??
      (details['remaining_image_ids'] as List?)?.length ??
      0;

  bool get undoable {
    if (details['unchanged'] == true) return false;
    switch (action) {
      case AgentGalleryAction.favorite:
      case AgentGalleryAction.unfavorite:
      case AgentGalleryAction.tags:
        final before = details['before'];
        final changes = arguments['changes'];
        return details['image_version'] is String &&
            before is Map &&
            changes is Map &&
            changes.keys.every(before.containsKey);
      case AgentGalleryAction.delete:
      case AgentGalleryAction.restore:
        if (details['image_ids'] is List) {
          final versions = details['image_versions'];
          return details['scope'] == 'library' &&
              imageIds.isNotEmpty &&
              versions is Map &&
              imageIds.every((id) => versions[id] is String);
        }
        return details['scope'] == 'library' &&
            details['image_version'] is String;
      case AgentGalleryAction.move:
        if (details['image_ids'] is List) {
          return imageIds.isNotEmpty &&
              details['image_versions'] is Map &&
              details['source_paths'] is Map &&
              imageIds.every(
                (id) =>
                    (details['image_versions'] as Map)[id] is String &&
                    (details['source_paths'] as Map)[id] is String,
              );
        }
        return details['image_version'] is String &&
            details['source_path'] is String;
      case AgentGalleryAction.collectionAdd:
      case AgentGalleryAction.collectionRemove:
        return imageIds.isNotEmpty &&
            details['collection_version'] is String &&
            details['before'] is Map &&
            details['image_versions'] is Map &&
            imageIds.every(
              (id) =>
                  (details['before'] as Map).containsKey(id) &&
                  (details['image_versions'] as Map)[id] is String,
            );
      default:
        return false;
    }
  }
}
