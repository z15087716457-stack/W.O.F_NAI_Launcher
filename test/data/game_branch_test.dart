import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/services/game_designer.dart';
import '../fixtures/branch_game.dart';

void main() {
  const model = (provider: 'test', id: 'local', effort: 'low');
  final start = GameSession.preview(apothecary(), seed: 90);
  final inventory = start.follow(0, 0, (_, _, _) => 1);
  final scope = BranchScope(inventory);
  test(
    'A19 one approved request sees current shared values only and creates an isolated route',
    () async {
      var sent = 0;
      final book = inventory.project.encode();
      final opened = await commissionBranch(
        scope: scope,
        brief: '在山下开店',
        model: model,
        run: (picked, system, body, stop) async {
          sent++;
          expect(picked, model);
          expect(jsonDecode(body), {
            'brief': '在山下开店',
            'existing': [for (final stat in scope.shared) stat.toJson()],
          });
          expect(scope.shared.map((s) => s.name), ['清心丹', '银钱']);
          expect(scope.shared.first.initial, 3);
          return (text: '```json\n$shopReply\n```', tokens: 25);
        },
        rehearse: (_, _, _) => fail('native panel did not require a script'),
        stop: NaiAgentCancellation(),
      );
      expect(sent, 1);
      expect(inventory.project.encode(), book);
      expect(inventory.project.panels, isEmpty);
      expect(opened.project.scene('quiet')!.choices, isEmpty);
      expect(opened.project.isEnding(opened.project.scene('quiet')!), isTrue);
      expect(
        opened.visit(opened.head).frame.encode(),
        inventory.visit(1).frame.encode(),
      );
      final ix = opened.commandAt(opened.head, '卖丹')!;
      final sold = opened.follow(
        opened.head,
        ix,
        (_, _, _) => 3,
        request: 'order',
      );
      expect(sold.visit(3).frame.values, {
        'pill': 2,
        'silver': 27,
        'key': 1,
        'secret': 10,
      });
      expect(
        sold.follow(3, ix, (_, _, _) => fail('duplicate'), request: 'order'),
        same(sold),
      );
      expect(inventory.visit(1).frame.values['pill'], 3);
    },
  );
  test(
    'A19 protected fields, ending changes, and non-local designs fail without editing the current game',
    () {
      for (final raw in [
        shopReply.replaceAll('pill', 'secret'),
        shopReply.replaceAll('pill', 'key'),
        shopReply.replaceAll('"target":""', '"target":"quiet"'),
        shopReply.replaceFirst('"title"', '"direction":{},"title"'),
        shopReply.replaceFirst('"label"', '"autoAt":100,"label"'),
        shopReply.replaceFirst('"body"', '"art":"other","body"'),
        shopReply.replaceFirst('"herbs"', '"yard"'),
        shopReply.replaceFirst('"卖丹"', '"炼丹"'),
        '{}',
      ]) {
        expect(() => scope.preview(raw), throwsFormatException, reason: raw);
      }
      final closed = inventory.follow(1, 1, (_, _, _) => 2);
      expect(BranchScope(closed).available, isFalse);
      expect(inventory.project.panels, isEmpty);
    },
  );
  test('A19 standby and canceled requests cannot build a game', () async {
    final stop = NaiAgentCancellation();
    var calls = 0;
    Future<GameSession> design(String brief) => commissionBranch(
      scope: scope,
      model: model,
      brief: brief,
      stop: stop,
      run: (_, _, _, _) async {
        calls++;
        stop.cancel();
        return (text: shopReply, tokens: 5);
      },
      rehearse: (_, _, _) => fail('cancelled'),
    );
    await expectLater(design(''), throwsFormatException);
    await expectLater(design('店铺'), throwsA(isA<NaiAgentToolError>()));
    await expectLater(design('店铺'), throwsA(isA<NaiAgentToolError>()));
    expect(calls, 1);
  });
  test('A19 a standalone custom layout must pass offline rehearsal', () async {
    const raw =
        '{"title":"望星台","program":{"settings":{},"initial":{},"player":"return 1"}}';
    Future<GameSession> design(bool success) => commissionBranch(
      scope: BranchScope(null),
      brief: '看星星',
      model: model,
      stop: NaiAgentCancellation(),
      run: (_, _, _, _) async => (text: raw, tokens: 1),
      rehearse: (_, _, _) async => {'played': success},
    );
    await expectLater(design(false), throwsFormatException);
    expect((await design(true)).project.title, '望星台');
    expect(() => scope.preview(raw), throwsFormatException);
  });
}
