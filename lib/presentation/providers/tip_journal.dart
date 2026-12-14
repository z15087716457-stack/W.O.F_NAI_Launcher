part of 'tips_provider.dart';

/// 本机只记日期、计数和进度。种子只在本次运行内比较，不保存输入内容。
class TipJournal {
  TipJournal({Map<String, int>? data, this.save}) : _data = data ?? {};

  final Map<String, int> _data;
  final void Function(Map<String, int>)? save;
  int? _seed;
  int _repeats = 0, _sessionImages = 0;

  // 本地日历日，不让夏令时改变相隔天数。
  static int _day(DateTime t) =>
      DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
  int _get(String key) => _data[key] ?? 0;
  void _flush() => save?.call(Map.of(_data));

  int get images => _get('images');
  int get words => _get('words');
  bool get publishedGame => _get('game') != 0;

  void visit(TipSurface topic) {
    final name = topic.name;
    _data['visits.$name'] = _get('visits.$name') + 1;
    _data['recent'] = topic.index;
    _flush();
  }

  void generated(int count, int? seed) {
    if (count == 0) return;
    _sessionImages += count;
    _repeats = seed != null && seed == _seed ? _repeats + 1 : 1;
    _seed = seed;
    _data['images'] = images + count;
    visit(TipSurface.studio);
  }

  void manuscript(int count) {
    // 同一份快照反复载入也只取峰值，不把改稿重复累计。
    final tier = _tier(count, _writing);
    if (tier <= words) return;
    _data['words'] = tier;
    _flush();
  }

  void published({required bool game}) {
    final key = game ? 'game' : 'book';
    if (_get(key) > 0) return;
    _data[key] = 1;
    _flush();
  }

  static int _tier(int value, Map<int, Tip> thresholds) =>
      thresholds.keys.lastWhere((x) => x <= value, orElse: () => 0);

  Tip? _milestone() {
    for (final (key, levels) in [
      ('game', {1: Tip.note((l) => l.tips_note_game)}),
      ('book', {1: Tip.note((l) => l.tips_note_book)}),
      ('words', _writing),
      ('images', _images),
    ]) {
      final tier = _tier(_get(key), levels);
      if (tier <= _get('seen.$key')) continue;
      _data['seen.$key'] = tier;
      return levels[tier];
    }
    return null;
  }

  Tip? encounter(TipSurface surface, DateTime time, int seed) {
    final day = _day(time);
    final splash = surface == TipSurface.splash;
    final last = _get('last');
    if (splash) {
      _data.putIfAbsent('first', () => day);
      _data['launches'] = last == day ? _get('launches') + 1 : 1;
      _data['last'] = day;
      _data['sessions'] = _get('sessions') + 1;
    }
    Tip? result;
    if (_get('noteDay') < day) {
      if (splash || surface == TipSurface.studio) {
        result = _milestone();
        if (splash && last > 0) {
          result ??= _calendar(time, day, last, seed);
        }
      }
      if (surface == TipSurface.generating) {
        if (_repeats >= 4 && day - _get('repeatDay') > 20) {
          _data['repeatDay'] = day;
          result = Tip.note((l) => l.tips_note_seed);
        } else if (_sessionImages >= 24 && day - _get('batchDay') > 20) {
          _data['batchDay'] = day;
          result = Tip.note((l) => l.tips_note_batch);
        }
      }
      if (result == null &&
          _get('sessions') >= 3 &&
          day - _get('storyDay') >= 2 &&
          (splash ||
              surface == TipSurface.studio ||
              surface == TipSurface.generating)) {
        final cursor = _get('story');
        if (cursor < _stories.length && (cursor % 3 != 0 || seed % 5 == 1)) {
          _data['story'] = cursor + 1;
          _data['storyDay'] = day;
          result = _stories[cursor];
        }
      }
      if (result != null) {
        _data['noteDay'] = day;
      }
    }
    if (splash || result != null) _flush();
    return result;
  }

  Tip? _calendar(DateTime t, int day, int last, int seed) {
    final first = DateTime.fromMillisecondsSinceEpoch(
      _get('first') * Duration.millisecondsPerDay,
      isUtc: true,
    );
    if (t.year > first.year && t.month == first.month && t.day == first.day) {
      return Tip.note((l) => l.tips_note_year);
    }
    if (day - last >= 30) return Tip.note((l) => l.tips_note_month);
    if (day - last >= 7) return Tip.note((l) => l.tips_note_week);
    if (t.month == 1 && t.day == 1) return Tip.note((l) => l.tips_note_january);
    if (day - _get('clockDay') < 7 || seed % 7 != 0) return null;
    final tip = _get('launches') >= 4
        ? Tip.note((l) => l.tips_note_again)
        : switch (t.hour) {
            < 5 => Tip.note((l) => l.tips_note_night),
            < 9 => Tip.note((l) => l.tips_note_early),
            14 || 15 => Tip.note((l) => l.tips_note_tea),
            _ => null,
          };
    if (tip != null) _data['clockDay'] = day;
    return tip;
  }

  Tip startupTip(DateTime time, int seed) {
    final recent = _data['recent'];
    final n = _get('sessions');
    final topic = n == 1
        ? TipSurface.splash
        : recent != null && n.isEven
        ? TipSurface.values[recent]
        : _topics[(n ~/ 2 + _get('first')) % _topics.length];
    // 画布上的长段落不塞进启动页两行的空间。
    return topicTip(
      topic == TipSurface.studio ? TipSurface.splash : topic,
      time,
      seed,
    );
  }

  Tip topicTip(TipSurface topic, DateTime time, int seed) {
    final name = topic.name;
    final visits = _get(
      'visits.${topic == TipSurface.splash ? TipSurface.studio.name : name}',
    );
    final n = _get('shown.$name');
    final tips = tipsFor(topic);
    final night = isTipNight(time);
    final beginner = visits < 3 && n < 3;
    final choices = [
      for (var i = 0; i < tips.length; i++)
        if ((topic == TipSurface.studio || tips[i].kind != TipKind.wolf) &&
            (!tips[i].night || night) &&
            (!beginner || tips[i].kind == TipKind.guide) &&
            (visits < 10 || n % 3 == 0 || tips[i].kind != TipKind.guide))
          i,
    ];
    final index = choices[(n + seed) % choices.length];
    final previous = _data['tip.$name'];
    final picked = previous == index && choices.length > 1
        ? choices[(n + seed + 1) % choices.length]
        : index;
    _data['shown.$name'] = n + 1;
    _data['tip.$name'] = picked;
    _flush();
    return tips[picked];
  }
}

const _topics = [
  TipSurface.writing,
  TipSurface.reading,
  TipSurface.lab,
  TipSurface.workshop,
  TipSurface.adventure,
  TipSurface.agent,
  TipSurface.splash,
];

final _writing = {
  1: Tip.note((l) => l.tips_note_chapter),
  10000: Tip.note((l) => l.tips_note_words1),
  100000: Tip.note((l) => l.tips_note_words2),
  1000000: Tip.note((l) => l.tips_note_words3),
};
final _images = {
  100: Tip.note((l) => l.tips_note_images1),
  1000: Tip.note((l) => l.tips_note_images2),
  10000: Tip.note((l) => l.tips_note_images3),
};

final _stories = [
  Tip.note((l) => l.tips_story_1),
  Tip.note((l) => l.tips_story_2),
  Tip.note((l) => l.tips_story_3),
  Tip.note((l) => l.tips_story_4),
  Tip.note((l) => l.tips_story_5),
  Tip.note((l) => l.tips_story_6),
  Tip.note((l) => l.tips_story_7),
  Tip.note((l) => l.tips_story_8),
  Tip.note((l) => l.tips_story_9),
  Tip.note((l) => l.tips_story_10),
  Tip.note((l) => l.tips_story_11),
  Tip.note((l) => l.tips_story_12),
  Tip.note((l) => l.tips_story_13),
  Tip.note((l) => l.tips_story_14),
  Tip.note((l) => l.tips_story_15),
  Tip.note((l) => l.tips_story_16),
  Tip.note((l) => l.tips_story_17),
  Tip.note((l) => l.tips_story_18),
  Tip.note((l) => l.tips_story_19),
  Tip.note((l) => l.tips_story_20),
  Tip.note((l) => l.tips_story_21),
  Tip.note((l) => l.tips_story_22),
  Tip.note((l) => l.tips_story_23),
  Tip.note((l) => l.tips_story_24),
  Tip.note((l) => l.tips_story_25),
  Tip.note((l) => l.tips_story_26),
  Tip.note((l) => l.tips_story_27),
  Tip.note((l) => l.tips_story_28),
  Tip.note((l) => l.tips_story_29),
  Tip.note((l) => l.tips_story_30),
  Tip.note((l) => l.tips_story_31),
  Tip.note((l) => l.tips_story_32),
  Tip.note((l) => l.tips_story_33),
  Tip.note((l) => l.tips_story_34),
  Tip.note((l) => l.tips_story_35),
  Tip.note((l) => l.tips_story_36),
  Tip.note((l) => l.tips_story_37),
  Tip.note((l) => l.tips_story_38),
  Tip.note((l) => l.tips_story_39),
  Tip.note((l) => l.tips_story_40),
  Tip.note((l) => l.tips_story_41),
  Tip.note((l) => l.tips_story_42),
  Tip.note((l) => l.tips_story_43),
  Tip.note((l) => l.tips_story_44),
  Tip.note((l) => l.tips_story_45),
];
