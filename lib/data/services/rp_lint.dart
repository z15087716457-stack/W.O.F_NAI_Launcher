part of 'rp_manual.dart';

typedef _Issue = void Function(String, String, [String]);

/// Only prove contradictions within a conjunction on one value. No attempt
/// to predict a GM, a player's decisions or JavaScript data flow.
bool _impossible(String key, RpMap spec, List<RpMap> clauses) {
  final type = RpRun.timeKeys.contains(key) ? 'integer' : spec['type'];
  if (type == 'bool' || type == 'enum') {
    final options = type == 'bool' ? [false, true] : rpStrings(spec['options']);
    return !options.any(
      (x) => clauses.every((c) => RpRun.matches({key: x}, c)),
    );
  }
  final numeric = const {'number', 'integer', 'item'}.contains(type);
  if (!numeric) {
    if (type == 'list') {
      return clauses.any((c) => c['op'] != 'contains' || c['value'] is! String);
    }
    if (type != 'text') return false;
    if (clauses.any(
      (c) =>
          !{'==', '!=', 'contains'}.contains(c['op'] ?? '==') ||
          c['value'] is! String,
    )) {
      return true;
    }
    final eq = clauses.where((c) => (c['op'] ?? '==') == '==').firstOrNull;
    return eq != null &&
        (!RpRun.valid(spec, eq['value']) ||
            !clauses.every((c) => RpRun.matches({key: eq['value']}, c)));
  }
  final integral = type != 'number';
  num low = spec['min'] as num? ?? (integral ? 0 : -1e9);
  num high = spec['max'] as num? ?? (type == 'integer' ? double.infinity : 1e9);
  if (type == 'item' && low < 0) low = 0;
  if (key == '@day') low = 1;
  if (key == '@time') high = 1439;
  var openLow = false, openHigh = false;
  final excluded = <num>{};
  for (final c in clauses) {
    final x = c['value'];
    if (x is! num || !x.isFinite) return true;
    final op = c['op'] ?? '==';
    if (op == '!=') {
      excluded.add(x);
      continue;
    }
    if (op == 'contains') return true;
    if (op == '>' || op == '>=' || op == '==') {
      if (x > low) {
        low = x;
        openLow = op == '>';
      } else if (x == low && op == '>') {
        openLow = true;
      }
    }
    if (op == '<' || op == '<=' || op == '==') {
      if (x < high) {
        high = x;
        openHigh = op == '<';
      } else if (x == high && op == '<') {
        openHigh = true;
      }
    }
  }
  if (integral) {
    low = openLow ? low.floor() + 1 : low.ceil();
    if (!high.isFinite) return false;
    high = openHigh ? high.ceil() - 1 : high.floor();
    return low > high ||
        excluded.where((x) => x >= low && x <= high && x == x.toInt()).length >=
            high - low + 1;
  }
  return low > high ||
      low == high && (openLow || openHigh || excluded.contains(low));
}

void _rulesLint(RpProject d, RpRun run, String root, _Issue issue) {
  final specs = run.specs;
  final links = run.links;
  final reads = <String>{}, writes = <String>{};
  final componentSources = <String>{
    for (final c in d.panels.where((c) => c.isScene))
      for (final k in c.editableRpFields) rpCell(c.id, k),
  };
  final groups = [
    'goals',
    'events',
    'schedule',
    'actions',
    'endings',
    'awards',
    'effects',
  ];
  final rules = d.rules;
  for (final group in groups) {
    for (final (i, row) in rpRows(rules[group]).indexed) {
      final path = '$root/rules/$group/$i';
      final conditions = rpRows(row['when']);
      final or = row['any'] == true;
      final tests = <String, List<RpMap>>{};
      final dead = <int>[];
      for (final (j, c) in conditions.indexed) {
        final key = c['key'];
        if (key is! String ||
            (!specs.containsKey(key) && !RpRun.timeKeys.contains(key))) {
          final target = links[key];
          issue(
            '$path/when/$j',
            target == null
                ? 'Unknown condition $key'
                : 'Use bound state $target instead of $key',
            or && conditions.length > 1 ? 'warning' : 'error',
          );
          dead.add(j);
          continue;
        }
        reads.add(key);
        (tests[key] ??= []).add(c);
        if (_impossible(key, rpMap(specs[key]), [c])) dead.add(j);
      }
      final impossible = or
          ? conditions.isNotEmpty && dead.length == conditions.length
          : dead.isNotEmpty ||
                tests.entries.any(
                  (e) => _impossible(e.key, rpMap(specs[e.key]), e.value),
                );
      if (impossible) {
        issue(
          '$path/when',
          'Unreachable $group condition · ${row['name'] ?? row['id'] ?? i}',
        );
      } else if (or) {
        for (final j in dead) {
          if (specs.containsKey(conditions[j]['key']) ||
              RpRun.timeKeys.contains(conditions[j]['key'])) {
            issue(
              '$path/when/$j',
              'Unreachable alternative · ${conditions[j]['key']}',
              'warning',
            );
          }
        }
      }
      final clock = rules['clock'] ?? 'off';
      if (clock == 'off' &&
          (group == 'events' || group == 'schedule') &&
          ((row['at'] as int? ?? 0) > run.minutes ||
              (row['delay'] as int? ?? 0) > 0)) {
        issue(
          path,
          'Clock is off. This scheduled event may never run',
          'warning',
        );
      }
      if ((group == 'events' || group == 'schedule') &&
          row['disabled'] == true) {
        issue(path, 'Event disabled', 'suggestion');
      }
      if (group == 'awards' && conditions.isEmpty) {
        issue(path, 'Award has no unlock condition', 'warning');
      }
      if (group == 'actions' && row['item'] is String && row['item'] != '') {
        final key = links['deck/${row['item']}'];
        if (key is String) reads.add(key);
      }
      if (!impossible &&
          row['disabled'] != true &&
          (group == 'events' ||
              group == 'schedule' ||
              group == 'actions' && row['narrate'] != true)) {
        writes.addAll(rpMap(row['set']).keys);
        writes.addAll(rpMap(row['add']).keys);
        reads.addAll(rpMap(row['add']).keys);
      }
    }
  }
  final states = rpRows(rules['states']);
  if (states.length >= 40) {
    issue(
      '$root/rules/states',
      'Review ${states.length} explicit states. Keep only continuity-critical facts in core context',
      'suggestion',
    );
  }
  for (final (i, s) in states.indexed) {
    final key = s['id'] as String, path = '$root/rules/states/$i';
    if (RpRun.timeKeys.contains(key)) {
      issue(path, 'Reserved read-only clock key $key');
    } else if (key.startsWith('@') ||
        key.startsWith('deck/') ||
        key.contains('/')) {
      issue(
        path,
        'Use a plain state id. Generated field and clock namespaces may collide with $key',
        'warning',
      );
    }
    final sources = links.entries
        .where((e) => e.value == key)
        .map((e) => e.key);
    final owner = s['owner'] ?? 'gm';
    final gm = s['gmVisible'] != false && owner != 'component';
    final component =
        owner != 'gm' &&
        s['private'] != true &&
        sources.any(componentSources.contains);
    final write =
        gm ||
        component ||
        writes.contains(key) ||
        sources.any((k) => k.startsWith('deck/'));
    final read =
        reads.contains(key) ||
        sources.isNotEmpty ||
        d.openings.any((o) => rpStrings(o.options['carry']).contains(key));
    if (!write && !read) {
      issue(path, 'No reader or writer · $key', 'warning');
    } else if (!write) {
      issue(
        path,
        'No known writer · $key. Check whether this is a constant',
        'warning',
      );
    } else if (!read) {
      issue(
        path,
        'No explicit consumer · $key. May be narrative context',
        'suggestion',
      );
    }
    if (s['type'] == 'enum' &&
        rpStrings(s['options']).toSet().length !=
            rpStrings(s['options']).length) {
      issue(path, 'Repeated enum options · $key', 'suggestion');
    }
  }
}

/// Conservative hints only. Real execution is tested by the WebView probe.
void _hostLint(String html, String path, _Issue issue) {
  final code = RegExp(
    r'<script\b[^>]*>([\s\S]*?)</script\s*>',
    caseSensitive: false,
  ).allMatches(html).map((m) => m[1]).join('\n');
  final scrub = code.replaceAll(
    RegExp(
      r'''/\*[\s\S]*?\*/|//[^\r\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*' '''
          .trim(),
    ),
    ' ',
  );
  final roots = <String>{'storyHost'};
  for (final m in RegExp(
    r'\b([a-zA-Z_]\w*)\s*=\s*(?:window\s*\.\s*)?storyHost\b(?!\s*\.)',
  ).allMatches(scrub)) {
    roots.add(m[1]!);
  }
  final members = <String>{};
  for (final m in RegExp(
    r'\b(?=(\w+)\s*\??\.\s*([A-Za-z_]\w*))',
  ).allMatches(scrub)) {
    if (roots.contains(m[1])) members.add(m[2]!);
  }
  for (final m in members.difference(SceneHtmlSanitizer.hostMembers)) {
    issue(path, 'Unknown storyHost member · storyHost.$m', 'warning');
  }
  if (members.any({'setState', 'sendAction', 'fillInput'}.contains)) {
    if (!members.any({'isGenerating', 'onGenerating'}.contains)) {
      issue(
        path,
        'Show when input is locked · isGenerating / onGenerating',
        'suggestion',
      );
    }
    if (!members.any({'isPaused', 'onPause'}.contains)) {
      issue(path, 'Handle suspended input · isPaused / onPause', 'suggestion');
    }
  }
}
