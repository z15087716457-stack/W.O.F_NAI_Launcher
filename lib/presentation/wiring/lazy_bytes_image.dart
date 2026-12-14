import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

class LazyBytesImage extends ImageProvider<LazyBytesImage> {
  const LazyBytesImage(this.owner, this.id, this.revision, this.readBytes);
  // Windows 的映射文件在解码期间会阻止删除。预览可撤销的素材时读完就关闭文件。
  factory LazyBytesImage.file(File file) =>
      LazyBytesImage(File, file.path, null, file.readAsBytes);
  final Object owner;
  final String id;
  final Object? revision;
  final Future<Uint8List?> Function() readBytes;

  @override
  Future<LazyBytesImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    LazyBytesImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await readBytes();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Image unavailable');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is LazyBytesImage &&
      identical(owner, other.owner) &&
      id == other.id &&
      revision == other.revision;
  @override
  int get hashCode => Object.hash(identityHashCode(owner), id, revision);
}
