import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_skills_provider.dart';

void main() {
  NaiAgentSkill skill(String name, String source) => NaiAgentSkill(
    key: '$source/$name',
    name: name,
    source: source,
    state: 'active',
    description: 'SKILL.md text',
  );

  test('built-in skills show the localized summary, others keep SKILL.md', () {
    final zh = lookupAppLocalizations(const Locale('zh'));
    final en = lookupAppLocalizations(const Locale('en'));
    expect(
      skill('nai-prompt', 'builtin').displayDescription(zh),
      zh.set_agSkillDescNaiPrompt,
    );
    expect(
      skill('nai-studio', 'builtin').displayDescription(zh),
      zh.set_agSkillDescNaiStudio,
    );
    expect(zh.set_agSkillDescNaiPrompt, isNot(en.set_agSkillDescNaiPrompt));
    // A user copy with the same name shows its own description.
    expect(
      skill('nai-prompt', 'global').displayDescription(zh),
      'SKILL.md text',
    );
    expect(skill('unknown', 'builtin').displayDescription(zh), 'SKILL.md text');
  });

  test('Chinese summaries mirror the shipped SKILL.md descriptions', () {
    final zh = lookupAppLocalizations(const Locale('zh'));
    for (final (name, text) in [
      ('nai-prompt', zh.set_agSkillDescNaiPrompt),
      ('nai-studio', zh.set_agSkillDescNaiStudio),
    ]) {
      final file = 'tool/nai_agent/skills/$name/SKILL.md';
      final line = RegExp(
        r'^description: (.*)$',
        multiLine: true,
      ).firstMatch(File(file).readAsStringSync())!.group(1)!.trim();
      expect(text, line, reason: file);
    }
  });

  test(
    'all supported bridge guides use active keys and current capabilities',
    () {
      for (final locale in [
        const Locale('en'),
        const Locale('zh'),
        const Locale('zh', 'TW'),
        const Locale('ja'),
        const Locale('ko'),
      ]) {
        final text = lookupAppLocalizations(locale);
        final guide = text.bridge_guide('launch-client');
        expect(guide, contains('studio_skills'));
        expect(guide, contains('launch-client'));
        expect(guide, isNot(contains('builtin/')));
        expect(
          text.set_agSkillDescNaiStudio,
          isNot(matches(RegExp('画风探索|畫風探索|style exploration'))),
        );
        expect(text.set_agSkillDescNaiPrompt, contains('NovelAI'));
      }
    },
  );
}
