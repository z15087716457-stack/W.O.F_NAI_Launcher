import '../../data/models/prompt_block/pill_document.dart';

/// 药丸标记字符区间（Unicode 私用区起始段）。
const int kPillMarkerBase = 0xE000;
const int kPillMarkerEnd = 0xF8FF;

/// 判断一个 UTF-16 code unit 是否为药丸标记字符。
///
/// 私用区全在 BMP 内，单 code unit 即单字符，无需处理代理对。
bool isPillMarkerCodeUnit(int codeUnit) {
  return codeUnit >= kPillMarkerBase && codeUnit <= kPillMarkerEnd;
}

/// A UTF-16 range in the original (marker-containing) document.
typedef PillAnchorRange = ({int start, int end});

/// Validated inline content, independent of any library block. Ranges refer to
/// the document before the operation, never to an intermediate replacement.
class PillInlineEdit {
  const PillInlineEdit({
    required this.start,
    required this.end,
    this.temp,
    this.translation,
    this.enabled = true,
  }) : assert((temp == null) != (translation == null));
  final int start;
  final int end;
  final PillTempContent? temp;
  final TranslationPill? translation;
  final bool enabled;
}

class PillAnchorException implements Exception {
  const PillAnchorException(this.code, {this.matches = 0});
  final String code;
  final int matches;
}

/// 药丸文档的不可变纯操作集。不依赖 Flutter，可独立单测。
abstract final class PillDocumentEditor {
  /// Match in stripMarkers(text), retaining original UTF-16 positions. A match
  /// may touch a marker, but must never span one or split a surrogate pair.
  static PillAnchorRange resolveAnchor(
    String text,
    String anchor, {
    int? occurrence,
  }) {
    if (anchor.isEmpty || stripMarkers(anchor) != anchor) {
      throw const PillAnchorException('invalid_position');
    }
    final offsets = <int>[];
    for (var i = 0; i < text.length; i++) {
      if (!isPillMarkerCodeUnit(text.codeUnitAt(i))) offsets.add(i);
    }
    final visible = stripMarkers(text);
    final matches = <int>[];
    var from = 0;
    while (from <= visible.length - anchor.length) {
      final index = visible.indexOf(anchor, from);
      if (index < 0) break;
      if (isUtf16Boundary(visible, index) &&
          isUtf16Boundary(visible, index + anchor.length)) {
        matches.add(index);
      }
      from = index + 1;
    }
    if (matches.isEmpty ||
        (occurrence != null &&
            (occurrence < 0 || occurrence >= matches.length))) {
      throw PillAnchorException('anchor_missing', matches: matches.length);
    }
    if (occurrence == null && matches.length > 1) {
      throw PillAnchorException('anchor_ambiguous', matches: matches.length);
    }
    final index = matches[occurrence ?? 0];
    final start = offsets[index], end = offsets[index + anchor.length - 1] + 1;
    if (end - start != anchor.length) {
      throw PillAnchorException(
        'anchor_crosses_marker',
        matches: matches.length,
      );
    }
    return (start: start, end: end);
  }

  static bool isUtf16Boundary(String text, int offset) =>
      offset >= 0 &&
      offset <= text.length &&
      !(offset > 0 &&
          offset < text.length &&
          text.codeUnitAt(offset - 1) >= 0xD800 &&
          text.codeUnitAt(offset - 1) <= 0xDBFF &&
          text.codeUnitAt(offset) >= 0xDC00 &&
          text.codeUnitAt(offset) <= 0xDFFF);

  /// 分配最小空闲标记字符；区间耗尽时抛 [StateError]（上限 6400 个实例）。
  static String allocateMarker(PillDocument document) {
    for (var code = kPillMarkerBase; code <= kPillMarkerEnd; code++) {
      final char = String.fromCharCode(code);
      if (!document.instances.containsKey(char)) return char;
    }
    throw StateError('Pill marker space exhausted');
  }

  /// 在 [offset] 处插入新实例标记，实例默认启用。
  static PillDocument insertBlock(
    PillDocument document, {
    required int offset,
    required String blockId,
    PillTempContent? temp,
    String prefix = '',
    bool useNegativeContent = false,
    String? bundleId,
    int rollScopeMask = 1,
  }) {
    final marker = allocateMarker(document);
    final safeOffset = offset.clamp(0, document.text.length);
    final text =
        document.text.substring(0, safeOffset) +
        prefix +
        marker +
        document.text.substring(safeOffset);
    final instances = Map<String, PillInstance>.of(document.instances);
    instances[marker] = PillInstance(
      blockId: blockId,
      temp: temp,
      useNegativeContent: useNegativeContent,
      bundleId: bundleId,
      rollScopeMask: rollScopeMask,
    );
    return document.copyWith(text: text, instances: instances);
  }

  /// 把 [marker] 的第 [occurrence] 次出现移动到 [newOffset]。
  ///
  /// 粘贴会产生同一字符的多处出现（共享同一实例），拖动药丸时
  /// 由渲染层告知拖的是第几次出现，避免误移另一份。
  static PillDocument moveMarker(
    PillDocument document, {
    required String marker,
    required int occurrence,
    required int newOffset,
  }) {
    final index = _occurrenceIndex(document.text, marker, occurrence);
    if (index < 0) return document;
    var text =
        document.text.substring(0, index) + document.text.substring(index + 1);
    var target = newOffset;
    if (index < newOffset) target -= 1;
    target = target.clamp(0, text.length);
    final removed = document.copyWith(text: text);
    text = text.substring(0, target) + marker + text.substring(target);
    return removed.copyWith(text: text);
  }

  /// 删除 [marker] 的全部出现并移除实例。未知标记（无实例）同样删字符。
  static PillDocument removeMarker(PillDocument document, String marker) {
    return _replaceMarkers(document, {marker: ''});
  }

  /// 将一个翻译块的所有出现位置还原为普通原文，并移除其翻译实例。
  static PillDocument unwrapTranslation(
    PillDocument document,
    String marker, {
    required String source,
  }) {
    if (document.instances[marker]?.translation == null ||
        !document.text.contains(marker)) {
      return document;
    }
    final instance = document.instances[marker]!;
    final plain = instance.enabled
        ? stripMarkers(instance.temporary ? instance.tempProjection! : source)
        : '';
    return _replaceMarkers(document, {marker: plain});
  }

  /// 将文档内全部翻译块展开为其当前原文，保留普通文字及库块标记。
  static PillDocument unwrapAllTranslations(PillDocument document) {
    final translations = <String, TranslationPill>{
      for (final entry in document.instances.entries)
        if (entry.value.translation case final translation?)
          entry.key: translation,
    };
    if (translations.isEmpty) return document;

    return _replaceMarkers(document, {
      for (final e in translations.entries)
        e.key: document.instances[e.key]!.enabled
            ? stripMarkers(
                document.instances[e.key]!.tempProjection ?? e.value.source,
              )
            : '',
    });
  }

  // A shared marker can occur on both sides of a heading. A single common
  // prefix/suffix diff cannot recover each intermediate offset.
  static PillDocument _replaceMarkers(
    PillDocument doc,
    Map<String, String> replacements,
  ) {
    final instances = Map<String, PillInstance>.of(doc.instances)
      ..removeWhere((k, _) => replacements.containsKey(k));
    final headers = <PromptSection>[];
    final out = StringBuffer();
    for (final part in doc.bodies) {
      out.write(part.separator);
      if (part.header case final header?) {
        headers.add(header.copyWith(offset: out.length));
      }
      for (var i = 0; i < part.text.length; i++) {
        final c = part.text[i];
        out.write(replacements[c] ?? c);
      }
    }
    return doc.copyWith(
      text: out.toString(),
      sections: headers,
      instances: instances,
    );
  }

  /// Expand just the selected occurrence using the same projection as sending.
  static PillDocument expandOccurrence(
    PillDocument document,
    String marker, {
    int occurrence = 0,
    required String? Function(String, PillInstance) resolveMarker,
    String? temporaryContent,
  }) {
    final index = _occurrenceIndex(document.text, marker, occurrence);
    if (index < 0 || !document.instances.containsKey(marker)) return document;
    final instance = document.instances[marker]!;
    final projection = temporaryContent != null && instance.temporary
        ? (instance.enabled ? stripMarkers(temporaryContent) : '')
        : projectWithMarker(document.copyWith(text: marker), resolveMarker);
    return reconcile(
      document,
      document.text.replaceRange(index, index + 1, projection),
    );
  }

  /// Split a shared marker before editing one occurrence. Return its new ID.
  static (PillDocument, String) isolateOccurrence(
    PillDocument document,
    String marker, {
    int occurrence = 0,
  }) {
    final index = _occurrenceIndex(document.text, marker, occurrence);
    if (index < 0 || !document.instances.containsKey(marker)) {
      return (document, marker);
    }
    if (!document.text.replaceRange(index, index + 1, '').contains(marker)) {
      return (document, marker);
    }
    final fresh = allocateMarker(document);
    final instances = Map<String, PillInstance>.of(document.instances)
      ..[fresh] = document.instances[marker]!;
    return (
      document.copyWith(
        text: document.text.replaceRange(index, index + 1, fresh),
        instances: instances,
      ),
      fresh,
    );
  }

  /// 设置实例启用态；实例不存在时原样返回。
  static PillDocument setEnabled(
    PillDocument document,
    String marker, {
    required bool enabled,
  }) {
    final instance = document.instances[marker];
    if (instance == null || instance.enabled == enabled) return document;
    final instances = Map<String, PillInstance>.of(document.instances);
    instances[marker] = instance.copyWith(enabled: enabled);
    return document.copyWith(instances: instances);
  }

  /// 文本被用户直接编辑后的对账：
  /// 文本中已消失的字符移除其实例；文本内容本身原样保留
  /// （未知标记字符留给渲染层显示为「失效」药丸，由用户点击清除）。
  static PillDocument reconcile(PillDocument document, String newText) {
    if (newText == document.text) return document;
    final instances = Map<String, PillInstance>.of(document.instances);
    instances.removeWhere((marker, _) => !newText.contains(marker));
    return document.copyWith(text: newText, instances: instances);
  }

  /// 投影为最终提示词：普通字符原样；标记字符按实例展开
  /// （启用 → [resolveInstance] 的内容；禁用/未知/已删块 → 空串）。
  /// 不做 trim、格式化、分隔符补全——与旧 Composer 的空串拼接语义一致。
  ///
  /// [resolveInstance] 收整个实例（P2.5）：固定模式解析块库内容，
  /// 随机模式读物化的 `currentRoll`——**投影永不 roll**（蓝图红线）。
  static String project(
    PillDocument document,
    String? Function(PillInstance instance) resolveInstance, {
    String? Function(String marker, PillInstance instance)? resolveMarker,
  }) {
    final text = document.enabledText;
    if (document.instances.isEmpty) return stripMarkers(text);
    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final codeUnit = text.codeUnitAt(i);
      if (!isPillMarkerCodeUnit(codeUnit)) {
        buffer.writeCharCode(codeUnit);
        continue;
      }
      final marker = String.fromCharCode(codeUnit);
      final instance = document.instances[marker];
      if (instance == null || !instance.enabled) continue;
      if (instance.temporary) {
        buffer.write(instance.tempProjection);
        continue;
      }
      if (instance.translation case final translation?) {
        buffer.write(translation.source);
        continue;
      }
      buffer.write(
        (resolveMarker == null
                ? resolveInstance(instance)
                : resolveMarker(marker, instance)) ??
            '',
      );
    }
    return buffer.toString();
  }

  /// Marker-aware projection convenience API. [project] remains the original
  /// instance-only API for callers that do not need marker identity.
  static String projectWithMarker(
    PillDocument document,
    String? Function(String marker, PillInstance instance) resolveMarker,
  ) {
    return project(document, (_) => null, resolveMarker: resolveMarker);
  }

  /// 剥掉全部药丸标记（含未知标记），用于外部纯文本摄入。
  static String stripMarkers(String text) {
    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      if (!isPillMarkerCodeUnit(text.codeUnitAt(i))) {
        buffer.writeCharCode(text.codeUnitAt(i));
      }
    }
    return buffer.toString();
  }

  /// 文本中 [marker] 的第 [occurrence]（0 起）次出现的下标；不存在返回 -1。
  static int _occurrenceIndex(String text, String marker, int occurrence) {
    var index = -1;
    for (var count = 0; count <= occurrence; count++) {
      index = text.indexOf(marker, index + 1);
      if (index < 0) return -1;
    }
    return index;
  }
}
