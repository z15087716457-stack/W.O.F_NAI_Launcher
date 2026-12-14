import 'package:flutter/material.dart';

import '../../../data/models/work_library.dart';

TextStyle literaryType(double size, Color color) => TextStyle(
  fontFamily: 'Cormorant Garamond',
  fontFamilyFallback: const ['Noto Serif SC', 'HarmonyOS Sans SC'],
  fontSize: size,
  fontWeight: FontWeight.w600,
  color: color,
  height: 1.26,
);

/// Original artwork and its matching binding colours from the approved shelf.
/// A title keeps its print when the shelf is sorted, filtered or reopened.
const _tones = [
  0xff1a454e,
  0xff684c80,
  0xff26625c,
  0xff8c4b32,
  0xff243764,
  0xff904c5e,
  0xff6c2429,
  0xff1f676d,
  0xff40556b,
  0xff62274b,
  0xff964d36,
  0xff5a405e,
];
const _paper = Color(0xfffff5dc), _binding = Color(0xffecd09d);
const _books = [7, 8, 5, 2, 11, 10, 1, 3, 4, 6, 9, 0];

int jacketPrint(LibraryWork work) {
  final index = (work.accession - 1) % _tones.length;
  return work.imprint.print ??
      (work.kind == WorkKind.book ? _books[index] : index);
}

Color jacketInk(LibraryWork work) => Color(_tones[jacketPrint(work)]);

Widget printImage(int index, {int width = 540}) => Image.asset(
  'assets/works/print$index.jpg',
  fit: BoxFit.cover,
  cacheWidth: width,
  excludeFromSemantics: true,
);

/// Decorative flyleaf. The covers are unlabelled prints, never phantom titles.
class JacketFan extends StatelessWidget {
  const JacketFan({super.key, required this.books});
  final bool books;

  @override
  Widget build(BuildContext context) {
    Widget print(int index, double x) {
      final main = x == 0;
      final radius = BorderRadius.horizontal(
        left: Radius.circular(books ? 3 : 8),
        right: const Radius.circular(8),
      );
      final width = main ? 132.0 : 110.0;
      return Transform.translate(
        offset: Offset(x, main ? 0 : 16),
        child: Transform.rotate(
          angle: x * .00165,
          child: Container(
            width: width,
            height: width * 1.5,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: const Color(0x42000000),
                  blurRadius: 20,
                  offset: Offset(main ? 0 : x / 18, 10),
                ),
              ],
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: const Color(0x29ffffff)),
              gradient: books
                  ? const LinearGradient(
                      colors: [
                        Color(0x55000000),
                        Color(0x10ffffff),
                        Color(0x55000000),
                        Color(0x25ffffff),
                        Colors.transparent,
                      ],
                      stops: [0, .038, .045, .058, .11],
                    )
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: printImage(index, width: 320),
          ),
        ),
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 364,
        height: 236,
        child: Stack(
          alignment: Alignment.center,
          children: [
            print(books ? 8 : 9, -92),
            print(books ? 5 : 4, 92),
            print(books ? 7 : 1, 0),
          ],
        ),
      ),
    );
  }
}

class WorkJacket extends StatelessWidget {
  const WorkJacket({super.key, required this.work, required this.image});
  final LibraryWork work;
  final JacketArt image;

  @override
  Widget build(BuildContext context) {
    final book = work.kind == WorkKind.book;
    final i = jacketPrint(work);
    final imprint = work.imprint;
    final ink = Color(_tones[i]);
    final pale = book && const [2, 5, 8, 10].contains(i);
    final paper = pale ? _paper : ink, type = pale ? ink : _paper;
    final custom = image.cover != null;
    final show = image.overlay;
    final vertical =
        !custom &&
        const [2, 6, 10].contains(i) &&
        work.title.characters.length < 7 &&
        image.logo == null;
    final full = custom || !book || const [7, 1, 6, 3].contains(i);
    final top = book || const [1, 4, 5, 7, 9].contains(i);
    final art = custom
        ? Image.memory(
            image.cover!,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          )
        : printImage(i);

    Widget title(Color color, double size, {bool column = false}) =>
        image.logo != null
        ? Image.memory(image.logo!, height: 66, fit: BoxFit.contain)
        : ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: column
                  ? double.infinity
                  : full
                  ? 110
                  : 54,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                // Reserve a second line before scaling a long title down.
                constraints: BoxConstraints(
                  maxWidth: column || work.title.characters.length <= 8
                      ? double.infinity
                      : (size + 4.5) *
                            (work.title.characters.length / 2).ceil().clamp(
                              6,
                              10,
                            ),
                ),
                child: Text(
                  column ? work.title.characters.join('\n') : work.title,
                  maxLines: column ? null : 3,
                  overflow: column ? null : TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: literaryType(size, color).copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: column
                        ? 1
                        : book
                        ? 4
                        : 3,
                    fontFamily: !book && (i == 4 || i == 9)
                        ? 'HarmonyOS Sans SC'
                        : 'Cormorant Garamond',
                    shadows: full
                        ? const [Shadow(color: Colors.black54, blurRadius: 8)]
                        : null,
                  ),
                ),
              ),
            ),
          );
    Widget line(String text, Color color, {bool author = false}) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        author ? text : text.toUpperCase(),
        maxLines: 1,
        style: literaryType(
          author ? 14 : 12,
          color,
        ).copyWith(letterSpacing: author ? 1.2 : 2.4),
      ),
    );

    final subtitle = imprint.subtitle;
    final author = imprint.author;
    const binding = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.black26,
            Colors.white10,
            Colors.black26,
            Colors.transparent,
          ],
          stops: [0, .024, .041, .075],
        ),
      ),
    );
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(book ? 3 : 6),
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: 240,
            height: 360,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: paper),
                if (!show)
                  art
                else if (full) ...[
                  art,
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: top
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        end: top ? Alignment.bottomCenter : Alignment.topCenter,
                        colors: [
                          book ? ink.withValues(alpha: .84) : Colors.black54,
                          Colors.transparent,
                          if (book) Colors.black54,
                        ],
                        stops: book ? const [0, .53, 1] : const [0, .48],
                      ),
                    ),
                  ),
                  if (book)
                    Positioned(
                      left: 14,
                      right: 9,
                      top: 9,
                      bottom: 9,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _paper.withValues(alpha: .62),
                            width: .8,
                          ),
                        ),
                      ),
                    ),
                  if (vertical && !book)
                    Positioned(
                      top: 27,
                      right: 23,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(5, 8, 5, 12),
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: .79),
                          border: Border.all(
                            color: _binding.withValues(alpha: .75),
                          ),
                        ),
                        child: title(_paper, 32, column: true),
                      ),
                    )
                  else
                    Positioned(
                      top: top ? (book ? 36 : 26) : null,
                      bottom: top ? null : 29,
                      left: book ? 25 : 14,
                      right: book ? 20 : 14,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          title(
                            book || i == 1 || i == 3 ? _paper : Colors.white,
                            book ? 31 : 36,
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 7),
                            line(subtitle, _paper),
                          ],
                        ],
                      ),
                    ),
                  if ((book && author.isNotEmpty) ||
                      (vertical && subtitle.isNotEmpty))
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 25,
                      child: line(
                        book ? author : subtitle,
                        _paper,
                        author: book,
                      ),
                    ),
                ] else if (vertical) ...[
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 210,
                    child: art,
                  ),
                  Positioned(
                    top: 25,
                    right: 22,
                    child: ColoredBox(
                      color: paper,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: title(type, 31, column: true),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 55,
                    right: 88,
                    bottom: 225,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        author.characters.join('\n'),
                        style: literaryType(14, type),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 23,
                    left: 24,
                    right: 90,
                    child: line(subtitle, type),
                  ),
                ] else ...[
                  Positioned(
                    left: 26,
                    right: 20,
                    top: 31,
                    child: Column(
                      children: [
                        if (subtitle.isNotEmpty)
                          line(subtitle, type)
                        else
                          const SizedBox(height: 15),
                        const SizedBox(height: 7),
                        title(type, 32),
                        const SizedBox(height: 14),
                        Container(width: 23, height: 1, color: type),
                        const SizedBox(height: 17),
                        ClipRRect(
                          borderRadius: i == 8 || i == 11
                              ? BorderRadius.circular(89)
                              : const BorderRadius.vertical(
                                  top: Radius.circular(93),
                                ),
                          child: SizedBox(width: 164, height: 174, child: art),
                        ),
                        const SizedBox(height: 17),
                        line(author, type, author: true),
                      ],
                    ),
                  ),
                ],
                if (book && show) binding,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A cloth binding keeps its ink and height as the shelf is reordered.
class BookSpine extends StatelessWidget {
  const BookSpine({super.key, required this.work});
  final LibraryWork work;

  @override
  Widget build(BuildContext context) {
    final name = work.title;
    final vertical = RegExp(
      r'[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]',
    ).hasMatch(name);
    final letters = name.characters;
    final byline = work.imprint.author;
    final ink = jacketInk(work);
    final title = literaryType(22, _paper).copyWith(
      letterSpacing: vertical ? 1.0 : 1.3,
      height: 1.24,
      shadows: const [
        Shadow(color: Colors.black26, offset: Offset(0, 1), blurRadius: 2),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        gradient: LinearGradient(
          colors: [
            Color.alphaBlend(Colors.black38, ink),
            Color.alphaBlend(Colors.white12, ink),
            ink,
            Color.alphaBlend(Colors.black12, ink),
            Color.alphaBlend(Colors.black38, ink),
          ],
          stops: const [0, .14, .44, .83, 1],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Column(
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                border: Border.symmetric(
                  horizontal: BorderSide(color: _binding, width: .65),
                ),
              ),
              child: SizedBox(width: double.infinity, height: 4),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: !vertical
                      ? RotatedBox(
                          quarterTurns: 1,
                          child: Text(name, style: title, maxLines: 1),
                        )
                      : letters.length <= 10
                      ? Text(letters.join('\n'), style: title)
                      : Row(
                          textDirection: TextDirection.rtl,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              letters
                                  .take((letters.length + 1) ~/ 2)
                                  .join('\n'),
                              style: title,
                            ),
                            Text(
                              letters
                                  .skip((letters.length + 1) ~/ 2)
                                  .join('\n'),
                              style: title,
                            ),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                byline.isEmpty
                    ? work.accession.toString().padLeft(2, '0')
                    : byline,
                style: literaryType(12, _binding).copyWith(letterSpacing: 1),
              ),
            ),
            const SizedBox(height: 10),
            const ColoredBox(
              color: _binding,
              child: SizedBox(width: double.infinity, height: .85),
            ),
          ],
        ),
      ),
    );
  }
}
