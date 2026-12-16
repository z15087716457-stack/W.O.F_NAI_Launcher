part of 'game_workshop_view.dart';

/// Independent of the project's editor script, including when that script fails.
class _ProjectFields extends StatefulWidget {
  const _ProjectFields({
    required this.value,
    required this.attach,
    required this.artwork,
  });
  final ProgramState value;
  final Future<String?> Function() attach;
  final ImageProvider Function(String) artwork;
  @override
  State<_ProjectFields> createState() => _ProjectFieldsState();
}

class _ProjectFieldsState extends State<_ProjectFields> {
  late final ProgramState value = jsonDecode(jsonEncode(widget.value));
  final invalid = <String>{}, folded = <String>{};

  Iterable<Widget> _rows(dynamic parent, String path, int level) sync* {
    final c = context.ui;
    final keys = parent is List
        ? Iterable<int>.generate(parent.length)
        : parent.keys;
    for (final key in keys) {
      final item = parent[key],
          label = key is int ? '#${key + 1}' : key.toString();
      final id = '$path/${Uri.encodeComponent(label)}';
      final group = item is List || item is Map;
      final art = item is String
          ? GameProgram.pictures(item).firstOrNull
          : null;
      final number = item is num;
      Widget cell;
      if (group) {
        cell = UiBtn(
          tone: UiBtnTone.ghost,
          size: UiBtnSize.small,
          onTap: () => setState(() {
            if (!folded.remove(id)) folded.add(id);
          }),
          children: [
            UiGlyph(
              folded.contains(id)
                  ? UiGlyphs.chevronRight
                  : UiGlyphs.chevronDown,
            ),
            Text('${item.length}'),
          ],
        );
      } else if (item is bool) {
        cell = UiPressable(
          onTap: () => setState(() => parent[key] = !item),
          builder: (ctx, _) => Padding(
            padding: const EdgeInsets.all(6),
            child: UiSwitch(value: item, activeColor: c.goldInk),
          ),
        );
      } else if (art != null) {
        cell = UiPressable(
          onTap: () async {
            final next = await widget.attach();
            if (next != null && mounted) {
              setState(() => parent[key] = 'art:$next');
            }
          },
          builder: (_, _) => ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image(
              image: widget.artwork(art),
              width: 66,
              height: 50,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const UiGlyph(UiGlyphs.image),
            ),
          ),
        );
      } else if (item == null) {
        cell = Text('null', style: UiText.sans(12, color: c.faint));
      } else {
        cell = UiTextInput(
          key: ValueKey('field$id'),
          value: item.toString(),
          onChanged: (input) {
            if (!number) {
              parent[key] = input;
              return;
            }
            final parsed = num.tryParse(input);
            if (parsed == null || !parsed.isFinite) {
              if (invalid.add(id)) setState(() {});
            } else {
              parent[key] = parsed;
              if (invalid.remove(id)) setState(() {});
            }
          },
        );
      }
      yield Container(
        key: ValueKey(id),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        padding: EdgeInsets.fromLTRB(level.clamp(0, 4) * 12.0, 7, 0, 7),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                label,
                style: UiText.sans(
                  13,
                  color: invalid.contains(id)
                      ? c.error
                      : group
                      ? c.ink
                      : c.muted,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              flex: 3,
              child: Align(alignment: Alignment.centerRight, child: cell),
            ),
          ],
        ),
      );
      if (group && !folded.contains(id)) yield* _rows(item, id, level + 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return StudioDialogFrame(
      title: l.gwBasic,
      subtitle: invalid.isEmpty ? l.gwBasicHint : l.gwFieldError,
      width: 640,
      bodyPadding: EdgeInsets.zero,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: _rows(value, '', 0).toList(),
        ),
      ),
      actions: [
        UiBtn(
          tone: UiBtnTone.ghost,
          onTap: () => Navigator.pop(context),
          children: [Text(l.common_cancel)],
        ),
        UiBtn(
          tone: UiBtnTone.solid,
          onTap: invalid.isEmpty ? () => Navigator.pop(context, value) : null,
          children: [Text(l.common_save)],
        ),
      ],
    );
  }
}
