/// Actual production bindings. Node schemas are verified against these names
/// by the host integration test; candidates never appear in settings or maps.
const naiAgentToolNames = [
  'studio_context',
  'image_read',
  'prompt_update',
  'prompt_set',
  'snapshot',
  'wiki_query',
  'tag_query',
  'tag_related',
  'block_query',
  'block_manage',
  'block_library',
  'block_organize',
  'settings_read',
  'settings_update',
  'generation_prepare',
  'generation_run',
  'generation_cancel',
  'gallery_query',
  'online_gallery',
  'studio_search',
  'gallery_manage',
  'gallery_collections',
  'gallery_files',
  'reference_manage',
  'reference_library',
  'image_local',
  'image_cloud',
  'image_generate',
  'ask_user',
  'read',
  'write',
  'edit',
  'bash',
];
const naiAgentDefaultToolNames = [
  'read',
  'write',
  'edit',
  'bash',
  'studio_context',
  'ask_user',
  'codemode',
];

/// One allowlist for each split entry. The two image channels share only status and cancel.
const studioSplitActions = <String, Set<String>>{
  'block_manage': {
    'insert',
    'instance_create',
    'instance_convert',
    'instance_update',
    'instance_unwrap',
    'instance_delete',
    'instance_promote',
    'section_add',
    'section_update',
    'section_remove',
    'text_replace',
  },
  'block_library': {'create', 'update', 'delete'},
  'block_organize': {
    'folder_create',
    'folder_update',
    'folder_move',
    'folder_delete',
    'folder_reorder',
    'block_reorder',
    'collection_create',
    'collection_update',
    'collection_move',
    'collection_delete',
    'collection_reorder',
    'collection_add',
    'collection_remove',
  },
  'gallery_manage': {'read', 'update', 'delete', 'restore', 'export', 'trash'},
  'gallery_collections': {
    'collections',
    'collection_members',
    'collection_create',
    'collection_update',
    'collection_delete',
    'collection_reorder',
    'collection_add',
    'collection_remove',
  },
  'gallery_files': {
    'folders',
    'folder_create',
    'folder_rename',
    'folder_move',
    'folder_delete_empty',
    'folder_sync',
    'move_file',
    'copy_file',
  },
  'image_local': {'list', 'upscale', 'pixel_snap', 'status', 'cancel'},
  'image_cloud': {'prepare', 'run', 'status', 'cancel'},
};

/// Only original umbrella names may route a moved action. New names are strict.
String canonicalStudioTool(String name, Object? action) {
  if (name == 'block_manage' || name == 'gallery_manage') {
    final family = name.split('_').first;
    for (final entry in studioSplitActions.entries) {
      if (entry.key.startsWith(family) && entry.value.contains(action)) {
        return entry.key;
      }
    }
  }
  if (name == 'image_tool' && action != 'status' && action != 'cancel') {
    for (final channel in ['image_local', 'image_cloud']) {
      if (studioSplitActions[channel]!.contains(action)) return channel;
    }
  }
  return name;
}
