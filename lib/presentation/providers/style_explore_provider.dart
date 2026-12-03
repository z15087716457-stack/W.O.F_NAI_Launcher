import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pill_workspace_provider.dart';

/// 套用候选前是否需要覆盖确认：仅检查实际会被覆盖的主提示词框（不无谓初始化负向框）。
final styleExploreNeedsOverwriteConfirmProvider = Provider<bool>((ref) {
  final positive = ref.watch(pillWorkspaceProvider(PillScopes.main));
  return positive.document.text.isNotEmpty ||
      positive.document.instances.isNotEmpty;
});
