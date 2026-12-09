// B03（10-24）：存储分类悬停显示来源目录；读取不完整的分类带警示，整体给一句说明。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';

import 'settings_test_harness.dart';

const _gb = 1024 * 1024 * 1024;

SettingsViewData _data({
  required bool incomplete,
  int thumbs = 0,
  int limit = 0,
  int draftBackups = 0,
  DateTime? at,
}) {
  final base = SettingsFixture.view(page: SettingsPageId.storage);
  return base.copyWith(
    storage: SettingsStorageData(
      slices: [
        const SettingsStorageSlice(
          SettingsStorageKind.images,
          31 * _gb,
          paths: [r'E:\A.I\NovelAI\outputs', r'D:\Pixiv'],
        ),
        if (draftBackups > 0)
          SettingsStorageSlice(
            SettingsStorageKind.draftBackups,
            draftBackups,
            paths: const [r'E:\A.I\NovelAI\user-data\draft-backups'],
          ),
        SettingsStorageSlice(
          SettingsStorageKind.other,
          2 * _gb,
          paths: const [r'E:\A.I\NovelAI\outputs'],
          incomplete: incomplete,
        ),
      ],
      diskLabel: 'E:',
      diskFree: 200 * _gb,
      incomplete: incomplete,
      thumbnailBytes: thumbs,
      thumbnailLimit: limit,
      thumbnailCount: 35493,
      measuredAt: at,
    ),
  );
}

void main() {
  testWidgets('完整统计：无警示，悬停列出来源目录', (t) async {
    await pumpSettings(t, data: _data(incomplete: false));
    final slice = find.byKey(const Key('storage-slice-images'));
    await t.ensureVisible(slice);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('storage-incomplete')), findsNothing);
    expect(find.byKey(const Key('storage-incomplete-other')), findsNothing);
    expect(
      t.widget<Tooltip>(slice).message,
      [r'E:\A.I\NovelAI\outputs', r'D:\Pixiv'].join('\n'),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('读取不完整：该分类带警示，提示条出现', (t) async {
    await pumpSettings(t, data: _data(incomplete: true));
    final warn = find.byKey(const Key('storage-incomplete-other'));
    await t.ensureVisible(warn);
    await t.pumpAndSettle();
    expect(warn, findsOneWidget);
    expect(find.byKey(const Key('storage-incomplete')), findsOneWidget);
    final tip = t.widget<Tooltip>(find.byKey(const Key('storage-slice-other')));
    expect(tip.message!.split('\n').length, 2);
    expect(t.takeException(), isNull);
  });

  // E06（10-27）：2.26 GB 不再四舍五入成 2.0；比例条按配额比例；悬停显示张数。
  testWidgets('缩略图配额：两位小数 + 比例条 + 张数提示', (t) async {
    await pumpSettings(
      t,
      data: _data(
        incomplete: false,
        thumbs: (2.26 * _gb).round(),
        limit: 20 * _gb,
        at: DateTime.now(),
      ),
    );
    final quota = find.byKey(const Key('thumb-quota'));
    await t.ensureVisible(quota);
    await t.pumpAndSettle();
    expect(find.textContaining('2.26'), findsOneWidget);
    expect(find.textContaining('/ 20 GB'), findsOneWidget);
    final bar = t.getSize(find.byKey(const Key('thumb-quota-bar')));
    final fill = t.getSize(
      find.descendant(
        of: find.byKey(const Key('thumb-quota-bar')),
        matching: find.byType(FractionallySizedBox),
      ),
    );
    expect(fill.width / bar.width, closeTo(2.26 / 20, .01));
    expect(t.widget<Tooltip>(quota).message, startsWith('35493 张缩略图'));
    expect(t.takeException(), isNull);
  });

  testWidgets('统计超过 5 分钟：进页面自动重算一次；新鲜的不重算', (t) async {
    final stale = await pumpSettings(
      t,
      data: _data(
        incomplete: false,
        thumbs: _gb,
        limit: 20 * _gb,
        at: DateTime.now().subtract(const Duration(minutes: 6)),
      ),
    );
    expect(stale.calls.where((c) => c == 'recomputeStorage').length, 1);
    final fresh = await pumpSettings(
      t,
      data: _data(
        incomplete: false,
        thumbs: _gb,
        limit: 20 * _gb,
        at: DateTime.now(),
      ),
    );
    expect(fresh.calls, isNot(contains('recomputeStorage')));
  });

  testWidgets('清理生图草稿备份：展示体积、二次确认并触发清理', (t) async {
    final harness = await pumpSettings(
      t,
      data: _data(
        incomplete: false,
        draftBackups: (1.58 * _gb).round(),
        at: DateTime.now(),
      ),
    );
    final btn = find.byKey(const Key('clean-draft-backups'));
    await t.ensureVisible(btn);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('draft-backups-size')), findsOneWidget);
    expect(find.textContaining('1.6 GB'), findsWidgets);

    await t.tap(btn);
    await t.pumpAndSettle();
    expect(find.text('清理生图草稿备份？'), findsOneWidget);
    await t.tap(find.text('清理').last);
    await t.pumpAndSettle();
    expect(harness.calls, contains('cleanDraftBackups'));
  });

  testWidgets('清理生图草稿备份：0 B 时禁用清理按钮', (t) async {
    await pumpSettings(
      t,
      data: _data(incomplete: false, draftBackups: 0, at: DateTime.now()),
    );
    final emptyBtn = find.byKey(const Key('clean-draft-backups'));
    await t.ensureVisible(emptyBtn);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('draft-backups-size')), findsOneWidget);
    await t.tap(emptyBtn);
    await t.pumpAndSettle();
    expect(find.text('清理生图草稿备份？'), findsNothing);
  });
}
