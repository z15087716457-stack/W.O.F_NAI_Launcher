import 'package:flutter/material.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_header.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_battery.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/style_lab/style_lab_page.dart';

Widget styleLabQuota({
  required bool openRight,
  int steps = 28,
  VoidCallback? onRefresh,
  VoidCallback? onSettings,
}) => Builder(
  builder: (context) => GenQuotaCapsule(
    openRight: openRight,
    fillColor: context.ui.labBox,
    quota: const GenQuota(
      battery: UiBattery(regular: 97, secondsPerPercent: 6000),
      anlas: 11488,
      subscriptionAnlas: 10000,
      purchasedAnlas: 1488,
    ),
    cost: 0,
    steps: steps,
    onRefresh: onRefresh ?? () {},
    onSettings: onSettings ?? () {},
  ),
);

StyleLabPage styleLabFixture({bool empty = false}) {
  final book = StyleBook.empty('Studio');
  if (!empty) book.active.add(StyleBlock('a', 'Ink', true, ['a', 'b']));
  return StyleLabPage(
    book: book,
    quota: styleLabQuota,
    blockPicker: (_) => const SizedBox.shrink(),
    readBlock: (_) => null,
    changed: () {},
    generate: () {},
    cancel: () {},
    pick: () async => null,
  );
}
