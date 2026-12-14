import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/app_language.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_provider.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_agent.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_edits.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'settings_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  test(
    'GM defaults preserve inline cues, interaction hooks and asset deltas',
    () {
      final zh = storyGmDefaultSystemPromptFor(AppLanguage.simplifiedChinese);
      final en = storyGmDefaultSystemPromptFor(AppLanguage.english);
      for (final prompt in [zh, en]) {
        for (final tag in [
          'pace',
          'pause',
          'tx',
          'say',
          'bgm',
          'amb',
          'sfx',
          'bg',
          'cue',
          'expr',
        ]) {
          expect(prompt, contains('<$tag '));
        }
        for (final entry in [
          '<ooc_chat>',
          '<proactive_event>',
          '<roll_result>',
          'board_agent',
          'lorebook_manage',
          'schedule_event',
          'roll_check',
          'deck_manage',
          'story_stage',
          'codemode',
        ]) {
          expect(prompt, contains(entry));
        }
        expect(prompt, isNot(contains('nai-prompt')));
      }
      expect(zh, contains('省略表示未变'));
      expect(en, contains('Omission means unchanged'));
    },
  );

  testWidgets('SettingsAgentPage renders Image/Text scope switcher in image scope and hides Story GM prompt', (
    tester,
  ) async {
    final base = SettingsFixture.view(page: SettingsPageId.agent);

    // 生图作用域：显示「生图 | 文字」胶囊，不显示故事主引擎提示词
    final rec = await pumpSettings(
      tester,
      data: base.copyWith(
        agent: base.agent.copyWith(scope: SettingsAgentScope.image),
      ),
      agentTab: 'instructions',
      window: 1280,
      dark: true,
    );

    expect(find.byKey(const Key('agent-scope-switch')), findsOneWidget);
    expect(find.byKey(const Key('agent-story-gm-base')), findsNothing);

    // 未修改草稿时直接点「文字」立即切换
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('agent-scope-switch')),
        matching: find.text('文字'),
      ),
    );
    await tester.pumpAndSettle();
    expect(rec.calls, contains('switchAgentScope:text'));
  });

  testWidgets('SettingsAgentPage shows Story GM prompt in text scope and guards unsaved drafts before scope switch', (
    tester,
  ) async {
    final base = SettingsFixture.view(page: SettingsPageId.agent);

    // 文字作用域：显示故事主引擎内置提示词（Pi GM），可展开编辑并保存
    final rec = await pumpSettings(
      tester,
      data: base.copyWith(
        agent: base.agent.copyWith(
          scope: SettingsAgentScope.text,
          storyGmPrompt: const SettingsSystemPrompt(
            builtin: 'Default Story GM prompt',
          ),
        ),
      ),
      agentTab: 'instructions',
      window: 1280,
      dark: true,
    );

    expect(find.byKey(const Key('agent-story-gm-base')), findsOneWidget);
    final gmToggle = find.byKey(const Key('agent-story-gm-toggle'));
    await tester.ensureVisible(gmToggle);
    await tester.tap(gmToggle);
    await tester.pumpAndSettle();

    final gmField = find.byKey(const Key('agent-story-gm-text'));
    expect(gmField, findsOneWidget);
    await tester.enterText(gmField, '自定义沉浸式跑团主持提示词');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agent-unsaved')), findsOneWidget);

    // 有未保存草稿时点击切回「生图」应弹出确认框保护，不直接切换
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('agent-scope-switch')),
        matching: find.text('生图'),
      ),
    );
    await tester.pumpAndSettle();
    expect(rec.calls, isNot(contains('switchAgentScope:image')));
    expect(find.byKey(const Key('settings-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();

    // 点击保存，回调接收到新文案
    await tester.tap(find.byKey(const Key('dock-保存')));
    await tester.pumpAndSettle();
    expect(rec.calls, contains('saveStoryGmPrompt:自定义沉浸式跑团主持提示词'));
  });

  test('SettingsAgentBackend strictly isolates image agent-data from text text-agent-data', () async {
    final tmp = await Directory.systemTemp.createTemp('settings_agent_scope_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });
    final imageStore = AgentWorkspaceStore(
      Directory('${tmp.path}/agent-data'),
    );
    final textStore = AgentWorkspaceStore(
      Directory('${tmp.path}/text-agent-data'),
      defaultSystemPromptBuilder: textAgentDefaultSystemPromptFor,
    );
    final imagePrefs = NaiAgentUiPreferences();
    final textPrefs = NaiAgentUiPreferences();

    final container = ProviderContainer(
      overrides: [
        naiAgentWorkspaceStoreProvider.overrideWithValue(imageStore),
        textAgentWorkspaceStoreProvider.overrideWithValue(textStore),
        naiAgentUiPreferencesProvider.overrideWith((_) => imagePrefs),
        textAgentUiPreferencesProvider.overrideWith((_) => textPrefs),
      ],
    );
    addTearDown(container.dispose);

    // 切到文字作用域，写入前置提示词、全局指令、故事主引擎提示词与最大步数
    container.read(settingsAgentScopeProvider.notifier).state =
        SettingsAgentScope.text;
    final backend = container.read(settingsAgentBackendProvider);
    await backend.saveInstructions(
      global: '文字模式全局补充指令',
      prefix: '文字模式前置置顶规则',
      expectedGlobal: '',
      expectedPrefix: '',
    );
    await backend.saveStoryGmPrompt(
      text: '自定义故事主引擎规则',
      expectedText: null,
    );
    await container
        .read(settingsValueStoreProvider)
        .write(SettingKey.agentMaxRequests, 64);

    // 验证写入精确落入 text-agent-data，且完全不污染 image agent-data
    final persistedText = await textStore.readSettings();
    final persistedImage = await imageStore.readSettings();
    expect(persistedText.globalInstructions, '文字模式全局补充指令');
    expect(persistedText.systemPromptPrefix, '文字模式前置置顶规则');
    expect(persistedText.customStoryGmPrompt, '自定义故事主引擎规则');
    expect(persistedText.maxRequestsPerRun, 64);

    expect(persistedImage.globalInstructions, isEmpty);
    expect(persistedImage.systemPromptPrefix, isEmpty);
    expect(persistedImage.customStoryGmPrompt, isNull);
    expect(persistedImage.maxRequestsPerRun, 32);

    // 验证 backend 随 scope 实时反映不同作用域的配置
    expect(backend.settings.maxRequestsPerRun, 64);
    expect(backend.settings.systemPromptPrefix, '文字模式前置置顶规则');
    container.read(settingsAgentScopeProvider.notifier).state =
        SettingsAgentScope.image;
    expect(backend.settings.maxRequestsPerRun, 32);
    expect(backend.settings.systemPromptPrefix, isEmpty);
  });
}
