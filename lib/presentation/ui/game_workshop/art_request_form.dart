part of 'art_desk.dart';

Future<GameArtBrief?> _request(
  BuildContext context,
  GameProject p, [
  GameArtBrief? prior,
]) {
  final l = context.l10n, c = context.ui;
  var role = prior?.role ?? ArtRole.cover,
      name = prior?.name ?? '',
      note = prior?.note ?? '',
      width = prior?.width.toString() ?? '800',
      height = prior?.height.toString() ?? '1200';
  String? target = prior?.target ?? p.scenes.firstOrNull?.id;
  return showStudioDialog<GameArtBrief>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (_, change) {
        final w = int.tryParse(width), h = int.tryParse(height);
        final valid =
            name.trim().isNotEmpty &&
            w != null &&
            h != null &&
            w > 0 &&
            h > 0 &&
            (!role.staged || target != null);
        return StudioDialogFrame(
          title: prior == null ? l.gwCommission : l.gwArtEdit,
          subtitle: p.title,
          width: 520,
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                UiTextInput(
                  key: const Key('art-name'),
                  value: name,
                  autofocus: true,
                  hint: l.gwArtName,
                  onChanged: (s) => change(() => name = s),
                ),
                if (prior == null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final r in ArtRole.values)
                        if (p.id.startsWith('shelf:')
                            ? r.jacket
                            : !r.staged || p.scenes.isNotEmpty)
                          UiFilterChip(
                            label: _role(ctx, r),
                            selected: role == r,
                            onTap: () => change(() {
                              role = r;
                              (width, height) = switch (r) {
                                ArtRole.cover => ('800', '1200'),
                                ArtRole.banner ||
                                ArtRole.backdrop => ('1600', '900'),
                                ArtRole.logo => ('960', '480'),
                                ArtRole.expression ||
                                ArtRole.portrait => ('1024', '1536'),
                                _ => ('1024', '1024'),
                              };
                            }),
                          ),
                    ],
                  ),
                if (prior == null && role.staged) ...[
                  Text(l.gwArtTarget, style: UiText.sans(12, color: c.muted)),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (i, page) in p.scenes.indexed)
                        UiFilterChip(
                          label: p.spoilerFree ? '#${i + 1}' : page.name,
                          selected: page.id == target,
                          onTap: () => change(() => target = page.id),
                        ),
                    ],
                  ),
                ],
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: UiTextInput(
                        value: width,
                        hint: l.gwArtWidth,
                        onChanged: (s) => change(() => width = s),
                      ),
                    ),
                    Text('×', style: UiText.mono(13, color: c.muted)),
                    Expanded(
                      child: UiTextInput(
                        value: height,
                        hint: l.gwArtHeight,
                        onChanged: (s) => change(() => height = s),
                      ),
                    ),
                    if (w != null && h != null && w > 0 && h > 0)
                      Flexible(
                        child: Text(
                          '${w ~/ w.gcd(h)}∶${h ~/ w.gcd(h)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(12, color: c.goldInk),
                        ),
                      ),
                  ],
                ),
                UiTextInput(
                  value: note,
                  hint: l.gwArtNote,
                  onChanged: (s) => note = s,
                ),
                if (role.transparent)
                  Text(l.gwArtTrans, style: UiText.sans(12, color: c.muted)),
              ],
            ),
          ),
          actions: [
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => Navigator.pop(ctx),
              children: [Text(l.common_cancel)],
            ),
            UiBtn(
              key: const Key('art-new-confirm'),
              tone: UiBtnTone.solid,
              onTap: valid
                  ? () => Navigator.pop(
                      ctx,
                      GameArtBrief(
                        project: p.id,
                        name: name.trim(),
                        role: role,
                        width: w,
                        height: h,
                        note: note.trim(),
                        target: role.staged ? target! : '',
                      ),
                    )
                  : null,
              children: [Text(prior == null ? l.gwCommission : l.common_save)],
            ),
          ],
        );
      },
    ),
  );
}
