import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:super_clipboard/super_clipboard.dart';

import '../../core/constants/api_constants.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/file_name_sanitizer.dart';
import '../../core/utils/vibe_file_parser.dart';
import '../../core/utils/localization_extension.dart';

class DroppedFileData {
  const DroppedFileData({
    required this.fileName,
    required this.bytes,
    this.sourceUri,
    this.sourcePath,
  });

  final String fileName;
  final Uint8List bytes;
  final Uri? sourceUri;
  final String? sourcePath;
}

class DroppedFileReader {
  DroppedFileReader._();

  static const int maxRemoteRawImageBytes = 256 * 1024 * 1024;
  static const Duration readTimeout = Duration(seconds: 10);
  static const Duration remoteTimeout = Duration(seconds: 30);
  static const Set<String> _imageExtensions = {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  };

  static final List<({FileFormat format, String extension})> _imageFormats = [
    (format: Formats.png, extension: 'png'),
    (format: Formats.jpeg, extension: 'jpg'),
    (format: Formats.webp, extension: 'webp'),
    (format: Formats.gif, extension: 'gif'),
    (format: Formats.bmp, extension: 'bmp'),
  ];

  static Future<DroppedFileData?> read(
    DataReader reader, {
    bool allowVibeFiles = false,
    bool allowRemoteImages = true,
    String logTag = 'DroppedFileReader',
  }) async {
    _logAvailableFormats(reader, logTag);

    final localFile = await _readLocalFile(
      reader,
      allowVibeFiles: allowVibeFiles,
      logTag: logTag,
    );
    if (localFile != null) {
      return localFile;
    }

    final directImage = await _readDirectImageFile(reader, logTag: logTag);
    if (directImage != null) {
      return directImage;
    }

    if (allowRemoteImages) {
      final remoteUri = await _readRemoteImageUri(reader, logTag: logTag);
      if (remoteUri != null) {
        return _downloadRemoteImage(remoteUri, logTag: logTag);
      }
    }

    return null;
  }

  /// 在 onPerformDrop 返回前发起原生读取；后续只等待已取得的 Future，
  /// 不再访问可能随 drop session 结束而失效的 reader。
  static Future<DroppedFileData?> capture(
    DataReader reader, {
    bool readLocalFiles = true,
    bool allowVibeFiles = false,
    bool allowRemoteImages = true,
    String logTag = 'DroppedFileReader',
  }) {
    final localUri = readLocalFiles && reader.canProvide(Formats.fileUri)
        ? _readValue(reader, Formats.fileUri, label: 'file URI', logTag: logTag)
        : Future<Uri?>.value();
    final imageReads = [
      for (final entry in _imageFormats)
        if (reader.canProvide(entry.format) &&
            // URI-backed files can be opened independently after the callback.
            !(reader.canProvide(Formats.fileUri) &&
                reader.isSynthesized(entry.format)))
          (
            extension: entry.extension,
            data: _readImageFile(
              reader,
              entry.format,
              label: entry.extension,
              logTag: logTag,
            ),
          ),
    ];
    final name = imageReads.isEmpty
        ? Future<String?>.value()
        : _safeSuggestedName(reader);
    Future<T?> value<T extends Object>(ValueFormat<T> format) =>
        allowRemoteImages && reader.canProvide(format)
        ? _readValue(reader, format, label: 'remote source', logTag: logTag)
        : Future<T?>.value();
    final remoteUri = value(Formats.uri);
    final html = value(Formats.htmlText);
    final text = value(Formats.plainText);

    return () async {
      final uri = await localUri;
      if (uri != null && uri.scheme == 'file') {
        final local = await _readLocalFileUri(
          uri,
          allowVibeFiles: allowVibeFiles,
          logTag: logTag,
        );
        if (local != null) return local;
      }
      for (final entry in imageReads) {
        final file = await entry.data;
        if (file == null || file.bytes.isEmpty) continue;
        return DroppedFileData(
          fileName: _ensureImageFileName(
            file.fileName ?? await name ?? 'dropped_image',
            fallbackExtension: entry.extension,
          ),
          bytes: file.bytes,
        );
      }
      if (allowRemoteImages) {
        final named = await remoteUri;
        var remote = _parseHttpUri(named?.uri.toString());
        if (remote == null) {
          final htmlText = await html;
          remote = htmlText == null ? null : extractImageUriFromText(htmlText);
        }
        if (remote == null) {
          final plainText = await text;
          remote = plainText == null
              ? null
              : extractImageUriFromText(plainText);
        }
        if (remote != null) return _downloadRemoteImage(remote, logTag: logTag);
      }
      return null;
    }();
  }

  @visibleForTesting
  static Uri? extractImageUriFromText(String text) {
    final normalized = _decodeBasicHtmlEntities(text);
    final attributePattern = RegExp(
      r'''(?:src|href)\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    );

    for (final match in attributePattern.allMatches(normalized)) {
      final uri = _parseHttpUri(match.group(1));
      if (uri != null) {
        return uri;
      }
    }

    final urlPattern = RegExp(r'''https?://[^\s"'<>]+''', caseSensitive: false);
    for (final match in urlPattern.allMatches(normalized)) {
      final uri = _parseHttpUri(match.group(0));
      if (uri != null) {
        return uri;
      }
    }
    return null;
  }

  @visibleForTesting
  static String inferFileNameFromUri(
    Uri uri, {
    String? contentType,
    String? contentDisposition,
  }) {
    final dispositionFileName = _extractContentDispositionFileName(
      contentDisposition,
    );
    final uriFileName = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.last
        : null;
    var fileName = _sanitizeFileName(
      dispositionFileName?.trim().isNotEmpty == true
          ? dispositionFileName!
          : (uriFileName?.trim().isNotEmpty == true
                ? uriFileName!
                : 'dropped_image'),
    );

    final extension = _extensionOf(fileName);
    if (!_imageExtensions.contains(extension)) {
      final inferredExtension =
          _extensionFromContentType(contentType) ??
          _extensionFromUriQuery(uri) ??
          'png';
      fileName = '$fileName.$inferredExtension';
    }
    return fileName;
  }

  static void _logAvailableFormats(DataReader reader, String logTag) {
    try {
      final formats = reader.getFormats(Formats.standardFormats);
      final details = formats
          .map(
            (format) => [
              format.toString(),
              if (reader.isVirtual(format)) 'virtual',
              if (reader.isSynthesized(format)) 'synthesized',
            ].join(':'),
          )
          .join(', ');
      AppLogger.d('Dropped data formats: $details', logTag);
    } catch (e) {
      AppLogger.d('Failed to inspect dropped data formats: $e', logTag);
    }
  }

  static Future<DroppedFileData?> _readLocalFile(
    DataReader reader, {
    required bool allowVibeFiles,
    required String logTag,
  }) async {
    if (!reader.canProvide(Formats.fileUri)) {
      return null;
    }

    final uri = await _readValue<Uri>(
      reader,
      Formats.fileUri,
      label: 'file URI',
      logTag: logTag,
    );
    if (uri == null) {
      return null;
    }
    return _readLocalFileUri(
      uri,
      allowVibeFiles: allowVibeFiles,
      logTag: logTag,
    );
  }

  static Future<DroppedFileData?> _readLocalFileUri(
    Uri uri, {
    required bool allowVibeFiles,
    required String logTag,
  }) async {
    try {
      final filePath = uri.toFilePath();
      final fileName = _sanitizeFileName(
        filePath.split(Platform.pathSeparator).last,
      );
      if (!_isAllowedLocalFile(fileName, allowVibeFiles: allowVibeFiles)) {
        AppLogger.w('Unsupported dropped local file: $fileName', logTag);
        return null;
      }

      final result = await compute(
        _readLocalFileInIsolate,
        _LocalFileReadRequest(filePath: filePath, fileName: fileName),
      );
      if (result == null) {
        AppLogger.w('Failed to read dropped local file: $filePath', logTag);
        return null;
      }

      return DroppedFileData(
        fileName: result.fileName,
        bytes: result.bytes,
        sourceUri: uri,
        sourcePath: filePath,
      );
    } catch (e) {
      AppLogger.w('Failed to resolve dropped local file URI: $e', logTag);
      return null;
    }
  }

  static bool _isAllowedLocalFile(
    String fileName, {
    required bool allowVibeFiles,
  }) {
    final extension = _extensionOf(fileName);
    if (_imageExtensions.contains(extension)) {
      return true;
    }
    return allowVibeFiles && VibeFileParser.isSupportedFile(fileName);
  }

  static Future<DroppedFileData?> _readDirectImageFile(
    DataReader reader, {
    required String logTag,
  }) async {
    final suggestedName = await _safeSuggestedName(reader);
    for (final imageFormat in _imageFormats) {
      if (!reader.canProvide(imageFormat.format)) {
        continue;
      }

      final file = await _readImageFile(
        reader,
        imageFormat.format,
        label: imageFormat.extension,
        logTag: logTag,
      );
      if (file == null) {
        continue;
      }

      final fileName = _ensureImageFileName(
        file.fileName ?? suggestedName ?? 'dropped_image',
        fallbackExtension: imageFormat.extension,
      );
      final bytes = file.bytes;
      if (bytes.isEmpty) {
        AppLogger.w('Dropped image file is empty: $fileName', logTag);
        continue;
      }

      return DroppedFileData(fileName: fileName, bytes: bytes);
    }
    return null;
  }

  static Future<Uri?> _readRemoteImageUri(
    DataReader reader, {
    required String logTag,
  }) async {
    if (reader.canProvide(Formats.uri)) {
      final namedUri = await _readValue<NamedUri>(
        reader,
        Formats.uri,
        label: 'URI',
        logTag: logTag,
      );
      final uri = _parseHttpUri(namedUri?.uri.toString());
      if (uri != null) {
        return uri;
      }
    }

    if (reader.canProvide(Formats.htmlText)) {
      final html = await _readValue<String>(
        reader,
        Formats.htmlText,
        label: 'HTML',
        logTag: logTag,
      );
      final uri = html == null ? null : extractImageUriFromText(html);
      if (uri != null) {
        return uri;
      }
    }

    if (reader.canProvide(Formats.plainText)) {
      final text = await _readValue<String>(
        reader,
        Formats.plainText,
        label: 'plain text',
        logTag: logTag,
      );
      final uri = text == null ? null : extractImageUriFromText(text);
      if (uri != null) {
        return uri;
      }
    }

    return null;
  }

  static Future<DroppedFileData?> _downloadRemoteImage(
    Uri uri, {
    required String logTag,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = remoteTimeout;
    try {
      final request = await client.getUrl(uri).timeout(remoteTimeout);
      request.followRedirects = true;
      request.headers.set(HttpHeaders.userAgentHeader, ApiConstants.userAgent);
      final response = await request.close().timeout(remoteTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.w(
          'Dropped remote image request failed: $uri status=${response.statusCode}',
          logTag,
        );
        await response.drain<void>();
        return null;
      }

      final contentType = response.headers.contentType?.mimeType;
      final contentDisposition = response.headers.value('content-disposition');
      final effectiveUri = response.redirects.isNotEmpty
          ? response.redirects.last.location
          : uri;
      if (!_isImageResponse(effectiveUri, contentType, contentDisposition)) {
        AppLogger.w(
          'Dropped remote URL is not an image: $uri contentType=$contentType',
          logTag,
        );
        await response.drain<void>();
        return null;
      }

      final fileName = inferFileNameFromUri(
        effectiveUri,
        contentType: contentType,
        contentDisposition: contentDisposition,
      );

      final builder = BytesBuilder(copy: false);
      var totalBytes = 0;
      await for (final chunk in response.timeout(remoteTimeout)) {
        totalBytes += chunk.length;
        if (totalBytes > maxRemoteRawImageBytes) {
          throw StateError(
            currentL10n.drop_remoteImageTooLarge(
              maxRemoteRawImageBytes ~/ (1024 * 1024),
            ),
          );
        }
        builder.add(chunk);
      }

      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        AppLogger.w('Dropped remote image is empty: $uri', logTag);
        return null;
      }

      AppLogger.i(
        'Downloaded dropped remote image: $fileName, bytes=${bytes.length}, uri=$uri',
        logTag,
      );
      return DroppedFileData(fileName: fileName, bytes: bytes, sourceUri: uri);
    } catch (e) {
      AppLogger.w(
        'Failed to download dropped remote image: $uri, error=$e',
        logTag,
      );
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static bool _isImageResponse(
    Uri uri,
    String? contentType,
    String? contentDisposition,
  ) {
    final mimeType = contentType?.toLowerCase();
    if (mimeType != null && mimeType.startsWith('image/')) {
      return true;
    }

    final fileNameFromUri = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.last
        : '';
    final fileNameFromDisposition = _extractContentDispositionFileName(
      contentDisposition,
    );
    return _imageExtensions.contains(_extensionOf(fileNameFromUri)) ||
        (fileNameFromDisposition != null &&
            _imageExtensions.contains(_extensionOf(fileNameFromDisposition))) ||
        _extensionFromUriQuery(uri) != null;
  }

  static Future<T?> _readValue<T extends Object>(
    DataReader reader,
    ValueFormat<T> format, {
    required String label,
    required String logTag,
  }) async {
    final completer = Completer<T?>();
    final progress = reader.getValue<T>(
      format,
      (value) {
        if (!completer.isCompleted) {
          completer.complete(value);
        }
      },
      onError: (e) {
        AppLogger.w('Failed to read dropped $label: $e', logTag);
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );
    if (progress == null) {
      return null;
    }
    return completer.future.timeout(
      readTimeout,
      onTimeout: () {
        AppLogger.w('Timed out reading dropped $label', logTag);
        return null;
      },
    );
  }

  static Future<({String? fileName, Uint8List bytes})?> _readImageFile(
    DataReader reader,
    FileFormat format, {
    required String label,
    required String logTag,
  }) async {
    final completer = Completer<({String? fileName, Uint8List bytes})?>();
    final progress = reader.getFile(
      format,
      (file) async {
        try {
          final bytes = await file.readAll();
          if (!completer.isCompleted) {
            completer.complete((fileName: file.fileName, bytes: bytes));
          }
        } catch (e) {
          AppLogger.w('Failed to read dropped $label bytes: $e', logTag);
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        }
      },
      onError: (e) {
        AppLogger.w('Failed to read dropped $label image: $e', logTag);
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
      synthesizeFilesFromURIs: false,
    );
    if (progress == null) {
      return null;
    }
    return completer.future.timeout(
      readTimeout,
      onTimeout: () {
        AppLogger.w('Timed out reading dropped $label image', logTag);
        return null;
      },
    );
  }

  static Future<String?> _safeSuggestedName(DataReader reader) async {
    try {
      return await reader.getSuggestedName().timeout(readTimeout);
    } catch (_) {
      return null;
    }
  }

  static String _ensureImageFileName(
    String fileName, {
    required String fallbackExtension,
  }) {
    final sanitized = _sanitizeFileName(fileName);
    final extension = _extensionOf(sanitized);
    if (_imageExtensions.contains(extension)) {
      return sanitized;
    }
    return '$sanitized.$fallbackExtension';
  }

  static Uri? _parseHttpUri(String? value) {
    if (value == null) {
      return null;
    }
    final trimmed = _stripUrlBoundaryPunctuation(
      _decodeBasicHtmlEntities(value.trim()),
    );
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    return uri;
  }

  static String _stripUrlBoundaryPunctuation(String value) {
    var result = value;
    while (result.isNotEmpty && '.,;'.contains(result[result.length - 1])) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  static String _decodeBasicHtmlEntities(String value) {
    return value
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#34;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static String _sanitizeFileName(String fileName) {
    return FileNameSanitizer.sanitize(fileName, fallback: 'dropped_image');
  }

  static String _extensionOf(String fileName) {
    final index = fileName.lastIndexOf('.');
    if (index < 0 || index == fileName.length - 1) {
      return '';
    }
    return fileName.substring(index + 1).toLowerCase();
  }

  static String? _extensionFromContentType(String? contentType) {
    switch (contentType?.toLowerCase().split(';').first.trim()) {
      case 'image/png':
        return 'png';
      case 'image/jpeg':
      case 'image/jpg':
        return 'jpg';
      case 'image/webp':
        return 'webp';
      case 'image/gif':
        return 'gif';
      case 'image/bmp':
      case 'image/x-ms-bmp':
        return 'bmp';
    }
    return null;
  }

  static String? _extensionFromUriQuery(Uri uri) {
    final format =
        uri.queryParameters['format'] ??
        uri.queryParameters['fm'] ??
        uri.queryParameters['ext'];
    if (format == null) {
      return null;
    }
    final normalized = format.toLowerCase().replaceAll('.', '');
    return _imageExtensions.contains(normalized) ? normalized : null;
  }

  static String? _extractContentDispositionFileName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    final utf8Match = RegExp(
      r'''filename\*=UTF-8''([^;]+)''',
      caseSensitive: false,
    ).firstMatch(value);
    if (utf8Match != null) {
      return Uri.decodeComponent(
        utf8Match.group(1)!.trim().replaceAll('"', ''),
      );
    }

    final quotedMatch = RegExp(
      r'''filename\s*=\s*"([^"]+)''',
      caseSensitive: false,
    ).firstMatch(value);
    if (quotedMatch != null) {
      return quotedMatch.group(1);
    }

    final plainMatch = RegExp(
      r'''filename\s*=\s*([^;]+)''',
      caseSensitive: false,
    ).firstMatch(value);
    return plainMatch?.group(1)?.trim();
  }
}

Future<_LocalFileReadResult?> _readLocalFileInIsolate(
  _LocalFileReadRequest request,
) async {
  try {
    final file = File(request.filePath);
    if (!await file.exists()) {
      return null;
    }
    return _LocalFileReadResult(
      fileName: request.fileName,
      bytes: await file.readAsBytes(),
    );
  } catch (_) {
    return null;
  }
}

class _LocalFileReadRequest {
  const _LocalFileReadRequest({required this.filePath, required this.fileName});

  final String filePath;
  final String fileName;
}

class _LocalFileReadResult {
  const _LocalFileReadResult({required this.fileName, required this.bytes});

  final String fileName;
  final Uint8List bytes;
}
