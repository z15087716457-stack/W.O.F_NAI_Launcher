// 生图页基准截图（中文浅色 / 深色）：用固定假数据锁定视觉。界面变了这里会失败。
// 只有界面方确认新样子后才更新基准：
//   flutter test --update-goldens test/presentation/ui/gen/gen_golden_test.dart
// 基准在 Windows + 内置真实字体下生成，其他系统跳过。
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/approved_visual_regions.dart';
import 'gen_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);
  final skip = !Platform.isWindows;

  Future<void> expandRefs(WidgetTester t) async {
    for (final k in ['img2img', 'vibe', 'precise']) {
      await tapKey(t, 'gen-ref-$k-row');
    }
    await t.drag(
      find.byKey(const Key('gen-left-scroll')),
      const Offset(0, -340),
    );
    await t.pumpAndSettle();
  }

  final positioning = GenFixture.characters();
  final dockSlots = GenSlots(
    editor: GenFixtureEditor.builder,
    dock: Container(
      color: const Color(0x11000000),
      alignment: Alignment.center,
      child: const Text('BlocksDock'),
    ),
  );

  // (文件名, 数据, 窗口宽, 窗口高, 也拍深色, 槽位, 交互)
  final scenes =
      <
        (
          String,
          GenViewData,
          double,
          double,
          bool,
          GenSlots?,
          Future<void> Function(WidgetTester)?,
        )
      >[
        ('main', GenFixture.view(), 1600, 1120, true, null, null),
        ('v45', GenFixture.view(v45: true), 1600, 1120, true, null, null),
        ('v3', GenFixture.v3(), 1600, 1120, false, null, null),
        ('generating', GenFixture.generating(), 1600, 1120, true, null, null),
        ('failed', GenFixture.failed(), 1600, 1120, false, null, null),
        ('empty', GenFixture.empty(), 1600, 1120, true, null, null),
        ('refs', GenFixture.refsFull(), 1600, 1120, true, null, expandRefs),
        ('characters', GenFixture.characters(), 1600, 1120, false, null, null),
        (
          'positioning',
          positioning.copyWith(
            canvas: GenCanvasData(
              focus: positioning.canvas.focus,
              info: positioning.canvas.info,
              positioning: true,
            ),
          ),
          1600,
          1120,
          true,
          null,
          null,
        ),
        (
          'drawer',
          GenFixture.view(v45: true),
          1600,
          1120,
          true,
          null,
          (t) async => tapKey(t, 'gen-params-toggle'),
        ),
        (
          'model-menu',
          GenFixture.view(),
          1600,
          1120,
          false,
          null,
          (t) async => tapKey(t, 'gen-model'),
        ),
        (
          'tools-menu',
          GenFixture.view(),
          1600,
          1120,
          true,
          null,
          (t) async => tapKey(t, 'gen-tool-menu'),
        ),
        (
          'display',
          GenFixture.view(),
          1600,
          1120,
          false,
          null,
          (t) async => tapKey(t, 'gen-display'),
        ),
        (
          'history-select',
          GenFixture.view(),
          1600,
          1120,
          false,
          null,
          (t) async {
            await tapKey(t, 'gen-history-select');
            await tapKey(t, 'gen-batch-tile-b2');
            await tapKey(t, 'gen-batch-tile-b3');
          },
        ),
        (
          'history-menu',
          GenFixture.view(),
          1600,
          1120,
          false,
          null,
          (t) async {
            await t.tap(
              find.byKey(const Key('gen-batch-tile-b2')),
              buttons: kSecondaryButton,
            );
            await t.pumpAndSettle();
          },
        ),
        ('narrow', GenFixture.view(v45: true), 1100, 760, false, null, null),
        (
          'collapsed-dock',
          GenFixture.view(
            layout: const GenLayout(
              leftOpen: false,
              historyOpen: false,
              dockOpen: true,
            ),
          ),
          1600,
          1120,
          false,
          dockSlots,
          null,
        ),
      ];

  for (final (name, data, window, height, both, slots, interact) in scenes) {
    for (final dark in both ? [false, true] : [false]) {
      final file = '$name${dark ? '-dark' : ''}';
      testWidgets(file, skip: skip, (t) async {
        debugDisableShadows = false;
        await pumpGen(
          t,
          data: data,
          window: window,
          height: height,
          dark: dark,
          slots: slots,
        );
        if (interact != null) {
          await interact(t);
          await t.pumpAndSettle();
          await precacheGen(t, const []);
        }
        final masks = <Rect>[];
        void allowFrame(Rect rect) {
          final outer = rect.inflate(3), inner = rect.deflate(3);
          masks.addAll([
            Rect.fromLTRB(outer.left, outer.top, outer.right, inner.top),
            Rect.fromLTRB(outer.left, inner.bottom, outer.right, outer.bottom),
            Rect.fromLTRB(outer.left, inner.top, inner.left, inner.bottom),
            Rect.fromLTRB(inner.right, inner.top, outer.right, inner.bottom),
          ]);
        }

        // 11-01: main-image frames now represent bulk selection only.
        // 11-02: history keeps browsing focus, and switches to checked frames
        // during bulk selection. Preserve the original PNG and image interiors.
        if (name == 'generating') {
          allowFrame(t.getRect(find.byKey(const Key('gen-tile-n1'))));
        }
        final historyFocus = find.byKey(const Key('gen-batch-focused'));
        if (historyFocus.evaluate().isNotEmpty) {
          allowFrame(t.getRect(historyFocus));
        }
        // The removed Model prefix shifts the whole model selector and its
        // anchored menu. Keep the reference PNGs and check the capsule in
        // gen_turbo_test, including both full mode labels and the quota gap.
        final modelCapsule = find.byKey(const Key('gen-model-capsule'));
        if (modelCapsule.evaluate().isNotEmpty) {
          final capsule = t.getRect(modelCapsule);
          // The original prefix took 47 px more than the new inset. V5
          // now uses 25 of those pixels for Turbo beside the full mode.
          final hasTurbo = find
              .byKey(const Key('gen-turbo'))
              .evaluate()
              .isNotEmpty;
          masks.add(
            capsule.expandToInclude(
              capsule.shift(Offset(hasTurbo ? 22 : 47, 0)),
            ),
          );
          if (name == 'model-menu') {
            final menu = t.getRect(find.byType(UiPopoverSurface));
            final model = t.getRect(find.byKey(const Key('gen-model')));
            expect(menu.left, closeTo(model.left, 1));
            expect(menu.top, greaterThanOrEqualTo(model.bottom));
            // Include both anchor positions and the popover shadow.
            masks.add(
              Rect.fromLTRB(
                menu.left - 48,
                capsule.top,
                menu.right + 47 + 48,
                menu.bottom + 60,
              ),
            );
          }
        }
        final tools = find.byKey(const Key('gen-tool-menu'));
        final prompt = find.byKey(const Key('gen-prompt'));
        if (tools.evaluate().isNotEmpty && prompt.evaluate().isNotEmpty) {
          final row = t.getRect(tools), card = t.getRect(prompt);
          masks.add(Rect.fromLTWH(card.left, row.top, card.width, row.height));
        }
        // 2026-10-27 D04（用户确认）：工具菜单里「全屏编辑」下新增「资源小窗」一行，
        // 菜单从这一行往下整体下移；只排除菜单本体从新行顶边到菜单底边，菜单外照旧锁定。
        final resources = find.byKey(const Key('gen-resource-windows'));
        if (resources.evaluate().isNotEmpty) {
          final row = t.getRect(resources);
          final menu = t.getRect(
            find
                .ancestor(
                  of: resources,
                  matching: find.byType(UiPopoverSurface),
                )
                .first,
          );
          masks.add(
            // 含菜单阴影（模糊约 30px，向下偏移）。2026-10-27 E05：「钉在头部」
            // 多一行「资源小窗」，菜单再高 34，底角软影外扩到 44 之外几像素，左右放宽到 52。
            Rect.fromLTRB(
              menu.left - 52,
              row.top,
              menu.right + 52,
              menu.bottom + 60,
            ),
          );
        }
        final translatePin = find.byKey(const Key('gen-pin-translate'));
        if (translatePin.evaluate().isNotEmpty) {
          final row = t.getRect(translatePin);
          masks.add(Rect.fromLTWH(row.left, row.top, 30, row.height));
        }
        // The user requested a persistent variation price slot. Preserve the
        // original prototype PNG and compare every pixel outside this bar.
        final canvasToolbar = find.byKey(const Key('gen-bar-top'));
        if (canvasToolbar.evaluate().isNotEmpty) {
          masks.add(
            t.getRect(canvasToolbar).inflate(22),
          ); // Includes its shadow.
        }
        // 2026-11-26: Vibe / Precise Reference cost rows switched from coin
        // glyph to official Anlas SVG icon; exclude only those 13x13 icons.
        for (final key in const [
          Key('gen-vibe-cost-icon'),
          Key('gen-precise-cost-icon'),
        ]) {
          final icon = find.byKey(key);
          if (icon.evaluate().isNotEmpty) {
            masks.add(t.getRect(icon));
          }
        }
        // 2026-12-07: V5 battery capsule replaces the old quota pill. Exclude
        // only the quota pill slot in the header (preserving model capsule and
        // the rest of the header and page).
        final quota = find.byKey(const Key('gen-quota'));
        if (quota.evaluate().isNotEmpty) {
          final q = t.getRect(quota);
          masks.add(Rect.fromLTRB(q.left - 8, q.top, q.right, q.bottom));
        }
        masks.addAll(promptEditorSlotRegions(t));
        await expectOutsideApprovedRegions(
          t,
          find.byKey(const Key('gen-capture')),
          'test/presentation/ui/gen/goldens/$file.png',
          masks,
        );
        await t.pumpWidget(const SizedBox());
        debugDisableShadows = true;
      });
    }
  }
}
