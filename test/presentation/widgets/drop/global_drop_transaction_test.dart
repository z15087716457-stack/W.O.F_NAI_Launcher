import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/services/image_metadata_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/widgets/drop/global_drop_handler.dart';
import 'package:nai_launcher/presentation/widgets/drop/image_destination_dialog.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';
import '../../../helpers/drop_session_fixture.dart';
import '../../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings, EmptyBlocks;
import '../../wiring/generation_backend_test.dart'
    show MemoryGenerationPlatform, SwitchingAuth;
import '../../wiring/generation_data_wiring_test.dart' show DataGeneration;
import '../../wiring/generation_reference_imports_test.dart' show ImportStorage;

void main() {
  prepareDropTestPlatform();
  late Directory root;
  late ProviderContainer c;
  late MemoryGenerationPlatform platform;
  final pixels = img.encodePng(img.Image(width: 512, height: 768));
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('gallery-drop-draft-');
    Hive.init(root.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await ImageMetadataService().initialize();
    platform = MemoryGenerationPlatform();
    c = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(SwitchingAuth.new),
        imageGenerationNotifierProvider.overrideWith(DataGeneration.new),
        generationPlatformProvider.overrideWithValue(platform),
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
        vibeLibraryStorageServiceProvider.overrideWithValue(ImportStorage()),
      ],
    );
    await c.read(promptBlockLibraryNotifierProvider.future);
    c
        .read(generationParamsNotifierProvider.notifier)
        .updateModel(ImageModels.animeDiffusionV45Full);
  });
  tearDown(() async {
    c.dispose();
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> until(WidgetTester t, bool Function() done) async {
    for (int i = 0; i < 200 && !done(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(done(), isTrue);
  }

  Future<void> drop(WidgetTester t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const GlobalDropHandler(child: Scaffold()),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await t.pumpAndSettle();
    final reader = HeldDropReader(bytes: pixels, name: 'drop.png');
    final session = FixtureDropSession([reader]);
    await t
        .widget<DropRegion>(find.byType(DropRegion))
        .onPerformDrop(session.perform());
    reader.callbackReturned = true;
    session.items.clear();
    reader.release.complete();
    await until(
      t,
      () => find.byType(ImageDestinationDialog).evaluate().isNotEmpty,
    );
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
  }

  Future<void> finish(WidgetTester t) async {
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  }

  for (final target in ['图生图', '风格迁移', '精准参考']) {
    testWidgets('global drop respects a busy generation for $target', (
      t,
    ) async {
      final generator =
          c.read(imageGenerationNotifierProvider.notifier) as DataGeneration;
      generator.publish(
        const ImageGenerationState(status: GenerationStatus.generating),
      );
      await drop(t);
      await t.tap(find.text(target));
      await until(t, () => find.text('另有操作正在进行').evaluate().isNotEmpty);
      final params = c.read(generationParamsNotifierProvider);
      expect(params.sourceImage, isNull);
      expect(params.vibeReferencesV4, isEmpty);
      expect(params.preciseReferences, isEmpty);
      expect(platform.backups, isEmpty);
      await finish(t);
    });
  }

  for (final scenario in [
    'success',
    'during chooser',
    'during backup',
    'account changed',
    'became busy',
    'backup failed',
  ]) {
    testWidgets('global img2img draft transaction: $scenario', (t) async {
      await drop(t);
      final params = c.read(generationParamsNotifierProvider.notifier);
      if (scenario == 'during chooser') params.updateSteps(39);
      if (scenario == 'during backup' || scenario == 'became busy') {
        platform.pending = Completer<void>();
      }
      if (scenario == 'account changed') {
        (c.read(authNotifierProvider.notifier) as SwitchingAuth)
            .changeAccount();
      }
      if (scenario == 'backup failed') platform.fail = true;
      await t.tap(find.text('图生图'));
      if (platform.pending != null) {
        await until(t, () => platform.backups.isNotEmpty);
        expect(c.read(generationParamsNotifierProvider).sourceImage, isNull);
        if (scenario == 'became busy') {
          (c.read(imageGenerationNotifierProvider.notifier) as DataGeneration)
              .publish(
                const ImageGenerationState(status: GenerationStatus.generating),
              );
        } else {
          params.updateSteps(39);
        }
        platform.pending!.complete();
      }
      final success = scenario == 'success';
      final expected = success
          ? '已添加到图生图'
          : scenario == 'backup failed'
          ? '导入失败'
          : '内容已修改，请重新读取';
      await until(t, () => find.text(expected).evaluate().isNotEmpty);
      final next = c.read(generationParamsNotifierProvider);
      if (success) {
        expect(next.sourceImage, orderedEquals(pixels));
        expect(platform.backups.single['sourceImage'], isNull);
      } else {
        expect(next.sourceImage, isNull);
        expect(find.text('已添加到图生图'), findsNothing);
        if (scenario.startsWith('during')) expect(next.steps, 39);
        expect(platform.backups, hasLength(platform.pending == null ? 0 : 1));
      }
      await finish(t);
    });
  }
}
