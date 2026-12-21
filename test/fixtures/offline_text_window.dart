// Shared by Flutter widget tests and the isolated Windows profile runner.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart'
    show textSoundscapeControllerProvider;
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/providers/prompt_assistant_config_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_chatgpt_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/providers/work_library_provider.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_studio_provider.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/design_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_rail.dart';
import 'package:nai_launcher/presentation/widgets/navigation/integrated_title_bar.dart';
import 'package:nai_launcher/presentation/wiring/game_examples.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/game_designer_wiring.dart';
import 'package:nai_launcher/presentation/wiring/text_navigation.dart';
import 'package:nai_launcher/presentation/wiring/text_studio_wiring.dart';

import 'ash_sea.dart';
import 'island_post.dart';

class _ShareSettings extends ShareImageSettingsNotifier {
  @override
  ShareImageSettings build() => const ShareImageSettings(protectionMode: false);
}

class _OfflineAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(accountId: 'test');
}

class _EmptyStorage extends SecureStorageService {
  @override
  Future<String?> read(String key) async => null;
}

class _Config extends StateNotifier<PromptAssistantConfigState>
    implements PromptAssistantConfigNotifier {
  _Config() : super(PromptAssistantConfigState.defaults());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<Override> offlineTextServices(
  WorkLibraryService library,
  TextStudioStorageService storage,
  WritingStudioService writing, {
  bool Function()? officialOnly,
}) {
  const offlineModels = [
    TextModelOption(
      modelId: 'host',
      providerId: 'test',
      isOfficialNai: false,
      displayName: '本地主持人',
      badge: '',
      subtitle: '',
    ),
    TextModelOption(
      modelId: TextModels.xialongV1,
      isOfficialNai: true,
      displayName: 'Xialong v1',
      badge: 'Opus',
      subtitle: '355B MoE',
    ),
  ];

  return [
    authNotifierProvider.overrideWith(_OfflineAuth.new),
    shareImageSettingsProvider.overrideWith(_ShareSettings.new),
    textStudioStorageServiceProvider.overrideWithValue(storage),
    textStudioAvailableModelsProvider.overrideWithValue(offlineModels),
    workLibraryProvider.overrideWithValue(library),
    promptAssistantConfigProvider.overrideWith((_) => _Config()),
    naiAgentChatGptProvider.overrideWith(
      (_) => NaiAgentChatGpt(
        _EmptyStorage(),
        const NaiAgentRuntimePaths(node: '', host: ''),
      ),
    ),
    designerDefaultsProvider.overrideWithValue(
      () async => const AgentSettings(),
    ),
    designerLaunchProvider.overrideWithValue(
      () async => (
        models: <DesignModel>[
          (
            id: 'test',
            provider: 'local',
            providerName: '本机测试',
            name: '示例模型',
            window: 65536,
            efforts: {'low': '低', 'high': '高'},
            effort: 'low',
          ),
          (
            id: 'short',
            provider: 'local',
            providerName: '本机测试',
            name: '小模型',
            window: 4096,
            efforts: <String, String>{},
            effort: null,
          ),
        ],
        selected: null,
      ),
    ),
    writingStudioServiceProvider.overrideWithValue(writing),
    textStudioControllerProvider.overrideWith(
      (ref) => TextStudioController(
        onRpProgress: library.rpProgress,
        soundscape: ref.read(textSoundscapeControllerProvider.notifier),
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () =>
            officialOnly?.call() == true ? [offlineModels.last] : offlineModels,
      ),
    ),
  ];
}

Future<(WritingProjectEntry, LibraryWork)> sampleBooks(
  WorkLibraryService library,
  WritingStudioService writing,
) async {
  late LibraryWork work;
  final series = await writing.createProject(
    name: '海',
    kind: WritingProjectKind.series,
    initialWorldName: '雾海来信',
  );
  await writing.saveRegistry(projects: [series], activeProjectId: series.id);
  for (final name in [
    '潮汐表',
    '越过群山',
    '木星以北',
    '远帆',
    '夜航',
    '冬日信笺',
    '无声之城',
    '雾海来信',
  ]) {
    await writing.writeTextFile(
      series,
      '正文/$name/01_灯塔.md',
      '暮色落在岛上，潮水刚好漫过最低一级台阶。',
    );
    await writing.writeTextFile(series, '正文/$name/02_回音.md', islandPost);
    work = await library.publishBook(
      writing,
      await writing.inspectWorkspace(series, world: name),
    );
  }

  return (series, work);
}

Future<void> prepareTextWindow(
  ProviderContainer providers,
  WritingProjectEntry series,
) async {
  final storage = providers.read(textStudioStorageServiceProvider);
  final library = providers.read(workLibraryProvider);
  final writing = providers.read(writingStudioServiceProvider);
  final ctrl = providers.read(textStudioControllerProvider.notifier);
  final story = ashSea(50);
  await storage.saveStories([story], lastActiveStoryId: story.id);
  await ctrl.ensureLoaded();
  await writing.loadCreationStatistics();
  await writing.writeTextFile(series, '正文/雾海来信/03_返航.md', islandPost);
  await providers.read(writingStudioControllerProvider.notifier).ensureLoaded();
  for (final sample in workshopSamples(library).reversed) {
    final game = await sample.open();
    library.saveDraft(game);
    final published = library.publishGame(game);
    if (game.world == null) continue;
    ctrl.saveWorldBook(game.title, game.world!);
    // Only the legacy branching sample has this specific pair of actions.
    if (sample.name != '十三楼怪谈') continue;
    final start = library.startGame(published);
    final read = library.advance(start, start.head, 0);
    library.advance(read, start.head, 1);
  }
  providers.read(studioWorkspaceModeProvider.notifier).state =
      StudioWorkspaceMode.text;
  final page = providers.read(textStudioSubPageProvider.notifier);
  page.state = TextStudioSubPage.novels;
}

Widget offlineTextWindow() => IntegratedTitleBarShell(
  deferToRoute: true,
  child: Consumer(
    builder: (context, ref, child) {
      final selected = textNavigationTarget(
        ref.watch(textStudioSubPageProvider),
      );
      return Row(
        children: [
          NavRail(
            data: NavViewData(
              current: NavPage.generation,
              reducedMotion: true,
              workspace: NavWorkspaceData(
                mode: NavWorkspaceMode.text,
                textPage: selected,
              ),
            ),
            ctrlHeld: false,
            tipsEnabled: true,
            onOpenTextPage: (next) =>
                ref.read(textStudioSubPageProvider.notifier).state =
                    textDestination(next),
            onOpenPage: (_) {},
            onAvatar: (_) {},
            onExpand: () {},
            onTasks: (_) {},
            onOpenUpdate: () {},
            onContextMenu: (_) {},
          ),
          Expanded(child: TextStudioWiring(onOpenImageGeneration: () {})),
        ],
      );
    },
  ),
);
