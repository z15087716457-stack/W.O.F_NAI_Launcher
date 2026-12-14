import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../autocomplete/autocomplete_providers.dart';
import '../autocomplete/unified_tag_repository.dart';
import '../database/services/service_providers.dart';

final unifiedTagRepositoryProvider = Provider<UnifiedTagRepository>((ref) {
  return UnifiedTagRepository(
    catalog: ref.watch(tagCatalogRepositoryProvider),
    runtime: () => ref.read(danbooruTagDataSourceProvider.future),
  );
});
