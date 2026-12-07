import 'dart:convert';

import '../../data/models/prompt_block/prompt_block.dart';
import '../utils/pill_document_editor.dart';

const _blockManifest =
    '\n\nReferenced prompt blocks (in order of mention; source data):\n';

/// The block selected by the user, frozen independently of later library edits.
class AgentBlockReference {
  AgentBlockReference(this.block, this.version);

  final PromptBlock block;
  final String version;

  String get mention =>
      '@${block.title.trim().isEmpty ? block.id : block.title}';

  late final String encoded = jsonEncode({
    ...block.toJson()..remove('sourcePath'),
    'version': version,
  });
}

/// The composer uses one UTF-16 code unit per block. Stored drafts and Pi use
/// readable mentions followed by a manifest, as with image attachments.
class AgentBlockText {
  const AgentBlockText(this.text, this.blocks);

  final String text;
  final Map<String, AgentBlockReference> blocks;

  factory AgentBlockText.fromPrompt(String prompt) {
    final start = _manifestStart(prompt);
    if (start < 0) return AgentBlockText(prompt, const {});
    final body = prompt.substring(0, start);
    final text = StringBuffer();
    final blocks = <String, AgentBlockReference>{};
    var end = 0;
    try {
      final rows = jsonDecode(prompt.substring(start + _blockManifest.length));
      if (rows is! List || rows.isEmpty) {
        return AgentBlockText(prompt, const {});
      }
      for (final row in rows) {
        if (row is! Map ||
            row['offset'] is! int ||
            row['block'] is! Map<String, dynamic>) {
          return AgentBlockText(prompt, const {});
        }
        final offset = row['offset'] as int;
        final data = row['block'] as Map<String, dynamic>;
        final reference = AgentBlockReference(
          PromptBlock.fromJson(data),
          data['version'] as String,
        );
        if (offset < end ||
            offset > body.length ||
            !body.startsWith(reference.mention, offset)) {
          return AgentBlockText(prompt, const {});
        }
        final marker = nextMarker(body, blocks);
        blocks[marker] = reference;
        text
          ..write(body.substring(end, offset))
          ..write(marker);
        end = offset + reference.mention.length;
      }
    } on FormatException {
      return AgentBlockText(prompt, const {});
    } on TypeError {
      return AgentBlockText(prompt, const {});
    }
    text.write(body.substring(end));
    return AgentBlockText(text.toString(), blocks);
  }

  static String nextMarker(
    String text,
    Map<String, AgentBlockReference> blocks,
  ) {
    for (var code = kPillMarkerBase; code <= kPillMarkerEnd; code++) {
      final marker = String.fromCharCode(code);
      if (!blocks.containsKey(marker) && !text.contains(marker)) return marker;
    }
    throw StateError('Pill marker space exhausted');
  }

  static int _manifestStart(String prompt) =>
      prompt.endsWith(']') ? prompt.lastIndexOf(_blockManifest) : -1;

  static String visibleText(String prompt) {
    final start = _manifestStart(prompt);
    return start < 0 ? prompt : prompt.substring(0, start);
  }

  String toPrompt({bool includeBlocks = true}) {
    if (blocks.isEmpty) return text;
    final visible = StringBuffer();
    final rows = <String>[];
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final block = blocks[text[i]];
      if (block == null) continue;
      visible.write(text.substring(start, i));
      if (includeBlocks) {
        rows.add('{"offset":${visible.length},"block":${block.encoded}}');
      }
      visible.write(block.mention);
      start = i + 1;
    }
    visible.write(text.substring(start));
    if (rows.isNotEmpty) visible.write('$_blockManifest[${rows.join(',')}]');
    return visible.toString();
  }
}
