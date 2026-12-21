part of 'rp_project.dart';

/// Inspect only markup embedded in this draft. Do not resolve URLs or run
/// author scripts. Identical bytes share a digest even across different cards.
class RpComponentMedia {
  RpComponentMedia(this.id, this.mime, this.bytes, this.broken);
  final String id, mime;
  final int bytes;
  final bool broken;
  final paths = <String>[];
  final _uris = <String>{};
  RpMap toJson() => {
    'id': id,
    'type': mime,
    'bytes': bytes,
    'uses': paths,
    'broken': broken,
  };

  static final _data = RegExp(
    r'''data:(?:image/|font/|application/(?:font-|x-font-|vnd\.ms-fontobject))[^'",;\s()<>]+(?:;[^'",()\s<>]*)?,[^'"()\s<>]*''',
    caseSensitive: false,
  );
  static final _tag = RegExp(
    r'''(?:\b(?:src|(?:xlink:)?href|poster)\s*=\s*['"]([^'"]+)['"]|url\(\s*['"]?([^'")]+))''',
    caseSensitive: false,
  );
  static final _def = RegExp(
    r'''\bid\s*=\s*['"]([^'"]+)['"]''',
    caseSensitive: false,
  );
  static bool signature(String type, List<int> bytes) {
    bool starts(String magic) =>
        bytes.length >= magic.length &&
        String.fromCharCodes(bytes.take(magic.length)) == magic;
    return switch (type.toLowerCase()) {
      'image/png' => starts('\x89PNG\r\n\x1a\n'),
      'image/jpg' || 'image/jpeg' => starts('\xff\xd8\xff'),
      'image/gif' => starts('GIF8'),
      'image/webp' =>
        starts('RIFF') && String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP',
      'image/svg+xml' =>
        utf8.decode(bytes, allowMalformed: true).contains('<svg'),
      'font/woff' || 'application/font-woff' => starts('wOFF'),
      'font/woff2' => starts('wOF2'),
      'font/otf' => starts('OTTO'),
      'font/ttf' => starts('\x00\x01\x00\x00') || starts('true'),
      _ => bytes.isNotEmpty,
    };
  }

  static void _walk(
    dynamic node,
    String path,
    String Function(String, String) visit,
  ) {
    if (node is List) {
      for (final (i, v) in node.indexed) {
        _walk(v, '$path/$i', visit);
      }
    } else if (node is RpMap) {
      for (final key in node.keys) {
        final x = node[key];
        if ((key == 'html' || key == 'svg') && x is String && x.isNotEmpty) {
          node[key] = visit(x, '$path/$key');
        } else if (x is List || x is Map) {
          _walk(x, '$path/$key', visit);
        }
      }
    }
  }

  static List<RpComponentMedia> scan(RpProject doc) {
    final all = <String, RpComponentMedia>{};
    _walk(doc.fields, '', (text, path) {
      final ids = _def.allMatches(text).map((m) => m[1]).toSet();
      for (final m in _data.allMatches(text)) {
        final raw = m[0]!;
        final type = raw.substring(5).split(RegExp('[;,]')).first.toLowerCase();
        List<int> bytes = [];
        try {
          bytes = UriData.parse(raw).contentAsBytes();
        } on FormatException {
          bytes = [];
        }
        final broken = !signature(type, bytes);
        final id = sha256.convert(broken ? utf8.encode(raw) : bytes).toString();
        final item = all.putIfAbsent(
          id,
          () => RpComponentMedia(id, type, bytes.length, broken),
        );
        item.paths.add(path);
        item._uris.add(raw);
      }
      for (final m in _tag.allMatches(text)) {
        final target = (m[1] ?? m[2]!).trim();
        if (target.startsWith('data:') ||
            target.startsWith('blob:') ||
            target.isEmpty ||
            target == '#') {
          continue;
        }
        final fragment = target.startsWith('#');
        final found = fragment && ids.contains(target.substring(1));
        final id = sha256.convert(utf8.encode('$path/$target')).toString();
        final item = all.putIfAbsent(
          id,
          () => RpComponentMedia(
            id,
            fragment ? 'svg/ref' : 'offline/ref',
            0,
            !found,
          ),
        );
        item.paths.add('$path · ${fragment ? target : 'url'}');
      }
      return text;
    });
    return all.values.toList();
  }

  bool get replaceable => _uris.isNotEmpty;
  RpProject replace(RpProject doc, List<int> bytes) {
    if (!replaceable || !signature(mime, bytes)) {
      throw const FormatException('Invalid media format');
    }
    final data = doc.fields;
    final uri = UriData.fromBytes(bytes, mimeType: mime).toString();
    var changed = false;
    _walk(data, '', (text, path) {
      if (!paths.contains(path)) return text;
      final result = text.replaceAllMapped(
        _data,
        (m) => _uris.contains(m[0]) ? uri : m[0]!,
      );
      if (result != text) {
        changed = true;
        if (path.endsWith('/html')
            ? !SceneHtmlSanitizer.validateSceneHtml(result).ok
            : SceneHtmlSanitizer.sanitizeBoardSvg(result) == null) {
          throw FormatException('Invalid or oversized component $path');
        }
      }
      return result;
    });
    if (!changed) throw const FormatException('Stale media reference');
    return RpProject.decode(jsonEncode(data));
  }
}
