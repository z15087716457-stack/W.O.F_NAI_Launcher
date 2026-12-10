import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comfyui/comfyui.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:nai_launcher/presentation/providers/category_operation_error.dart';
import 'package:nai_launcher/presentation/providers/comfyui/comfyui_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';

void main() {
  group('ARB parity', () {
    late Map<String, dynamic> english;

    setUpAll(() {
      english = _readArb('lib/l10n/app_en.arb');
    });

    for (final locale in const ['en', 'ja', 'zh', 'zh_TW', 'ko']) {
      test('$locale does not contain duplicate top-level keys', () {
        final keys = _topLevelKeys('lib/l10n/app_$locale.arb');
        final counts = <String, int>{};
        for (final key in keys) {
          counts.update(key, (count) => count + 1, ifAbsent: () => 1);
        }
        final duplicates = counts.entries
            .where((entry) => entry.value > 1)
            .map((entry) => entry.key)
            .toSet();

        expect(duplicates, isEmpty);
      });

      test('$locale metadata belongs to existing messages', () {
        final localized = _readArb('lib/l10n/app_$locale.arb');
        final orphaned = _metadataKeys(localized)
            .map((key) => key.substring(1))
            .toSet()
            .difference(_messageKeys(localized));
        expect(orphaned, isEmpty);
      });
    }

    for (final locale in const ['ja', 'zh', 'zh_TW', 'ko']) {
      test('$locale matches the template keys and metadata', () {
        final localized = _readArb('lib/l10n/app_$locale.arb');

        expect(_messageKeys(localized), _messageKeys(english));
        expect(_metadataKeys(localized), _metadataKeys(english));

        for (final key in _messageKeys(english)) {
          expect(
            _placeholders(localized[key] as String),
            _placeholders(english[key] as String),
            reason: 'Placeholder mismatch for $key in $locale',
          );
        }
      });
    }

    test('Korean messages contain no Chinese characters or kana', () {
      final korean = _readArb('lib/l10n/app_ko.arb');
      final hanOrKana = RegExp(r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]');
      final offenders = [
        for (final key in _messageKeys(korean))
          if (hanOrKana.hasMatch(korean[key] as String)) key,
      ];
      expect(offenders, isEmpty);
    });

    test('template does not contain unreferenced message keys', () {
      final references = _productionLocalizationReferences();
      final unused = _messageKeys(english).difference(references).toList()
        ..sort();

      expect(
        unused,
        isEmpty,
        reason:
            'Remove ARB messages with no production reference:\n${unused.join('\n')}',
      );
    });
  });

  group('localized provider errors', () {
    final localizations = <String, AppLocalizations>{
      for (final locale in AppLocalizations.supportedLocales)
        locale.toString(): lookupAppLocalizations(locale),
    };

    test('ComfyUI errors are localized at the UI boundary', () {
      const state = ComfyUITaskState(
        status: ComfyUITaskStatus.failed,
        errorCode: ComfyUITaskErrorCode.workflowNotFound,
        errorDetails: 'upscale',
      );

      expect(
        state.localizedError(localizations['en']!),
        'Workflow not found: upscale',
      );
      expect(
        state.localizedError(localizations['ja']!),
        'ワークフローが見つかりません: upscale',
      );
      expect(state.localizedError(localizations['zh']!), '未找到工作流：upscale');
    });

    test('ComfyUI generic failures and timeouts do not expose fallbacks', () {
      const genericFailure = ComfyUITaskState(
        status: ComfyUITaskStatus.failed,
        errorCode: ComfyUITaskErrorCode.executionFailed,
      );
      const timeout = ComfyUITaskState(
        status: ComfyUITaskStatus.failed,
        errorCode: ComfyUITaskErrorCode.timeout,
      );

      expect(
        genericFailure.localizedError(localizations['en']!),
        'ComfyUI execution failed',
      );
      expect(
        genericFailure.localizedError(localizations['ja']!),
        'ComfyUI の実行に失敗しました',
      );
      expect(
        genericFailure.localizedError(localizations['zh']!),
        'ComfyUI 执行失败',
      );
      expect(
        timeout.localizedError(localizations['en']!),
        'The ComfyUI task timed out after 10 minutes',
      );
      expect(
        timeout.localizedError(localizations['ja']!),
        'ComfyUI タスクが 10 分でタイムアウトしました',
      );
      expect(
        timeout.localizedError(localizations['zh']!),
        'ComfyUI 任务已在 10 分钟后超时',
      );
    });

    test('gallery errors retain details in every locale', () {
      const error = LocalGalleryError(
        LocalGalleryErrorCode.refreshFailed,
        details: 'disk unavailable',
      );

      for (final l10n in localizations.values) {
        final message = error.localized(l10n);
        expect(message, isNotEmpty);
        expect(message, contains('disk unavailable'));
      }
    });

    test('bulk-operation errors are localized before display', () {
      const error = BulkOperationError(
        BulkOperationErrorCode.undoFailed,
        details: 'history unavailable',
      );

      expect(
        error.localized(localizations['en']!),
        'Undo failed: history unavailable',
      );
      expect(
        error.localized(localizations['ja']!),
        '元に戻せませんでした: history unavailable',
      );
      expect(error.localized(localizations['zh']!), '撤销失败：history unavailable');
    });

    test('category errors are localized before display', () {
      const error = CategoryOperationError(
        CategoryOperationErrorCode.invalidMove,
      );

      expect(
        error.localized(localizations['en']!),
        'A category cannot be moved under one of its descendants',
      );
      expect(error.localized(localizations['ja']!), '子孫カテゴリの下には移動できません');
      expect(error.localized(localizations['zh']!), '不能将分类移动到它的子孙分类下');
      expect(error.localized(localizations['zh_TW']!), '不能將分類移動到它的子孫分類下');
    });
  });

  test('Placeholder messages are generated for every locale', () {
    final english = lookupAppLocalizations(const Locale('en'));
    final japanese = lookupAppLocalizations(const Locale('ja'));
    final chinese = lookupAppLocalizations(const Locale('zh'));

    expect(japanese.stats_unitMonth, '月');
    expect(chinese.common_enabled, '已启用');
    expect(english.networkError_requestFailed(429), 'Request failed (429)');
    expect(
      japanese.networkError_connectionTimeout,
      '接続がタイムアウトしました。ネットワーク接続を確認してください。',
    );
    expect(chinese.networkError_insufficientAnlas, 'Anlas 不足');
  });

  test('Vibe detail surfaces use generated translations', () {
    final english = lookupAppLocalizations(const Locale('en'));
    final japanese = lookupAppLocalizations(const Locale('ja'));

    expect(english.refs_usedTimes(5, 'today'), '5 times · last today');
    expect(japanese.refs_saveDefault, '既定値として保存');
  });

  test('additional visible surfaces use generated translations', () {
    final english = lookupAppLocalizations(const Locale('en'));
    final japanese = lookupAppLocalizations(const Locale('ja'));
    final chinese = lookupAppLocalizations(const Locale('zh'));

    expect(english.editor_shiftEdges, 'Shift Edges');
    expect(japanese.editor_shiftEdges, 'エッジをシフト');
    expect(chinese.editor_shiftEdges, '扩展边缘');
    expect(
      english.gallery_readImageFailed('denied'),
      'Failed to read image: denied',
    );
    expect(japanese.gen_history, '履歴');
    expect(chinese.refs_dropReplacePreview, '把新图拖到这里 = 换掉预览图（不影响编码）');
    expect(english.router_pageNotFound('missing'), 'Page not found: missing');
  });
}

Map<String, dynamic> _readArb(String path) {
  return jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
}

List<String> _topLevelKeys(String path) {
  final keyPattern = RegExp(r'^ {0,2}"([^"]+)"\s*:');
  return File(path)
      .readAsLinesSync()
      .map(keyPattern.firstMatch)
      .whereType<RegExpMatch>()
      .map((match) => match.group(1)!)
      .toList();
}

Set<String> _messageKeys(Map<String, dynamic> arb) {
  return arb.keys.where((key) => !key.startsWith('@')).toSet();
}

Set<String> _metadataKeys(Map<String, dynamic> arb) {
  return arb.keys
      .where((key) => key.startsWith('@') && key != '@@locale')
      .toSet();
}

Set<String> _placeholders(String message) {
  return RegExp(
    r'\{([A-Za-z0-9_]+)\}',
  ).allMatches(message).map((match) => match.group(1)!).toSet();
}

Set<String> _productionLocalizationReferences() {
  final references = <String>{};
  final commentPattern = RegExp(r'//[^\n]*|/\*[\s\S]*?\*/');
  final wsAroundDot = RegExp(r'\s*\.\s*');
  final memberAccess = RegExp(r'\.([A-Za-z_][A-Za-z0-9_]*)\b');
  final shortL10nReceiver = RegExp(r'(?:^|[^A-Za-z0-9_])l\??$');
  final identifier = RegExp(r'[A-Za-z_][A-Za-z0-9_]*');
  final localizationExtension = RegExp(
    r'extension\s+\w+\s+on\s+AppLocalizations\b',
  );
  final generatedLocalization = RegExp(
    r'(?:^|/)lib/l10n/app_localizations(?:_[a-z]+)?\.dart$',
  );

  bool looksLikeL10nReceiver(String prefix) {
    final lower = prefix.toLowerCase();
    if (lower.contains('l10n') ||
        lower.contains('applocalizations') ||
        lower.contains('localizations') ||
        lower.contains('messages') ||
        lower.contains('i18n')) {
      return true;
    }
    return shortL10nReceiver.hasMatch(prefix);
  }

  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;

    final normalizedPath = entity.path.replaceAll('\\', '/');
    if (generatedLocalization.hasMatch(normalizedPath)) continue;

    final content = entity.readAsStringSync();
    final stripped = content.replaceAll(commentPattern, '');
    final compact = stripped.replaceAll(wsAroundDot, '.');
    for (final match in memberAccess.allMatches(compact)) {
      final name = match.group(1)!;
      if (name.isEmpty) continue;
      final start = match.start > 40 ? match.start - 40 : 0;
      final prefix = compact.substring(start, match.start).trim();
      if (looksLikeL10nReceiver(prefix)) {
        references.add(name);
      }
    }

    // AppLocalizations extensions can access generated getters without a dot.
    if (localizationExtension.hasMatch(stripped)) {
      references.addAll(
        identifier.allMatches(stripped).map((match) => match.group(0)!),
      );
    }
  }

  return references;
}
