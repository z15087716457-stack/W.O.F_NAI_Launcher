part of 'rp_workshop.dart';

extension _RpVersions on _RpWorkshopState {
  List<Widget> versions() {
    final history = widget.versions(doc.id, historyLimit);
    return [
      label(l.rpwHistoryHelp),
      for (final (i, v) in history.indexed)
        section(
          'v${v.number}  ·  ${v.time.toLocal().toString().substring(0, 16)}',
          [
            if (v.reason.isNotEmpty) label(v.reason),
            btn(
              l.rpwDifferent,
              () => compareRevision(v),
              key: 'compare-${v.number}',
            ),
            if (i == 0 && v.task.isNotEmpty && v.source == 'designer')
              btn(l.rpwTask, () {
                final group = widget
                    .versions(doc.id, revision + 1)
                    .takeWhile(
                      (r) => r.source == 'designer' && r.task == v.task,
                    );
                if (group.isNotEmpty) compareRevision(group.last);
              }),
          ],
        ),
      if (history.length == historyLimit)
        btn(l.rpwMore, () => refresh(() => historyLimit += 30)),
    ];
  }

  Future<void> compareRevision(RpRevision v) async {
    final seen = revision;
    final before = widget.past(doc.id, v.number);
    if (before == null) return;
    final previous = before.fields, now = doc.fields;
    final keys = doc.differences(before);
    final selected = <String>{};
    final action = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => StudioDialogFrame(
          title: '${l.rpwDifferent} · v${v.number}',
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                for (final k in keys) ...[
                  toggle(
                    k,
                    selected.contains(k),
                    () => update(() {
                      if (!selected.add(k)) selected.remove(k);
                    }),
                  ),
                  SelectableText(
                    '− ${jsonEncode(now[k])}\n+ ${jsonEncode(previous[k])}',
                    maxLines: 6,
                    style: UiText.mono(11, color: c.muted),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            btn(l.common_cancel, () => Navigator.pop(ctx), ghost: true),
            btn(l.stageRpCopy, () => Navigator.pop(ctx, 'copy')),
            if (keys.isNotEmpty)
              btn(
                selected.isEmpty ? l.rpwRestore : l.rpwRestorePart,
                () => Navigator.pop(ctx, 'restore'),
                primary: true,
                key: 'restore-version',
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (doc.id != before.id || revision != seen || dirty) {
      refresh(() => error = l.stageRpConflict);
      return;
    }
    if (action == 'copy') {
      final old = before.fields..['id'] = rpId();
      selectDoc((project: RpProject.decode(jsonEncode(old)), revision: 0));
      dirty = true;
      flush();
      return;
    }
    try {
      final next = selected.isEmpty
          ? before
          : doc.restoreFields(before, selected);
      if (next.brokenRefs.isNotEmpty) {
        throw FormatException(next.brokenRefs.join(', '));
      }
      change(() {
        doc = next;
        opening = next.defaultOpening;
        index = 0;
        actorId = null;
        epoch++;
      });
      flush();
    } on Object catch (e) {
      refresh(() => error = '$e');
    }
  }

  List<Widget> resources() {
    final uses = doc.mediaUses;
    final embedded = RpComponentMedia.scan(doc);
    final names = <String, String>{
      if (doc.cover.isNotEmpty) doc.cover: l.stageRpProject,
      for (final b in doc.backgrounds) b.fileName: b.name,
      for (final a in doc.actors)
        for (final f in a.referencedFileNames) f: a.name,
      for (final a in doc.audio) a.fileName: a.name,
    };
    final sizes = {for (final f in uses.keys) f: widget.mediaSize(f)};
    return [
      _EditorText(
        key: const ValueKey('rp-lookup'),
        id: 'rp-lookup',
        value: resourceSearch,
        lines: 1,
        hint: l.rpwFind,
        change: (s) => refresh(() => resourceSearch = s),
      ),
      label(
        '${uses.length}  ·  ${(sizes.values.where((n) => n > 0).fold(0, (a, b) => a + b) / 1048576).toStringAsFixed(2)} MB',
      ),
      if (embedded.isNotEmpty)
        section(l.rpwEmbedded, [
          for (final item in embedded)
            if ('${item.mime} ${item.paths}'.toLowerCase().contains(
              resourceSearch.toLowerCase(),
            )) ...[
              label(
                '${item.mime} · ${item.bytes} B · ${item.id.substring(0, 8)}',
              ),
              if (item.broken) label(l.rpwMissing),
              if (item.paths.length > 1)
                label('${l.rpwDuplicate} ×${item.paths.length}'),
              for (final path in item.paths.toSet()) label(path),
              if (item.replaceable && widget.pickComponent != null)
                btn(
                  l.rpwReplace,
                  () => run(() async {
                    final seen = doc.encode();
                    final data = await widget.pickComponent!(item.mime);
                    if (data == null || !mounted || doc.encode() != seen) {
                      return;
                    }
                    final next = item.replace(doc, data);
                    if (!await confirm(l.rpwReplace) ||
                        !mounted ||
                        doc.encode() != seen) {
                      return;
                    }
                    change(() {
                      doc = next;
                      epoch++;
                    });
                  }),
                ),
            ],
        ]),
      for (final f in uses.keys)
        if ('${names[f]} $f ${uses[f]}'.toLowerCase().contains(
          resourceSearch.toLowerCase(),
        ))
          section(names[f] ?? f, [
            label(
              sizes[f]! < 0
                  ? l.stageRpMissing
                  : '${(sizes[f]! / 1024).toStringAsFixed(1)} KB  ·  ×${uses[f]!.length}',
            ),
            if (doc.indirectOnly(uses[f]!)) label(l.rpwUnused),
            if (uses[f]!.length > 1)
              label('${l.rpwDuplicate} ×${uses[f]!.length}'),
            for (final ref in uses[f]!) label(ref),
            btn(
              l.rpwReplace,
              () => run(() async {
                final base = doc.encode();
                final audio = doc.audio.any((a) => a.fileName == f);
                final replacement = audio
                    ? (await widget.pickAudio())?.fileName
                    : await widget.pickImage(l.rpwReplace);
                if (replacement == null || !mounted || base != doc.encode()) {
                  return;
                }
                if (!await confirm(l.rpwReplace) ||
                    !mounted ||
                    base != doc.encode()) {
                  return;
                }
                final obj = doc.fields;
                for (final ref in uses[f]!) {
                  if (!ref.toLowerCase().endsWith('filename') &&
                      !ref.endsWith('/cover') &&
                      !ref.contains('/assets/')) {
                    continue;
                  }
                  final parts = ref.split('/').skip(1).toList();
                  dynamic parent = obj;
                  for (final k in parts.take(parts.length - 1)) {
                    parent = parent is List
                        ? parent[int.parse(k)]
                        : (parent as Map)[k];
                  }
                  if (parent is Map && parent[parts.last] == f) {
                    parent[parts.last] = replacement;
                  }
                }
                final next = RpProject.decode(jsonEncode(obj));
                change(() {
                  doc = next;
                  epoch++;
                });
              }),
            ),
          ]),
    ];
  }
}
