import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../network/proxy_service.dart';
import 'rag_client.dart';

class RagModelDownloadProgress {
  const RagModelDownloadProgress(
    this.received,
    this.total, {
    this.checking = false,
    this.bytesPerSecond = 0,
  });
  final int received, total, bytesPerSecond;
  final bool checking;
  double get fraction => total == 0 ? 0 : (received / total).clamp(0, 1);
}

class RagEmbeddingFiles {
  const RagEmbeddingFiles({this.path, this.partial = false});
  final String? path;
  final bool partial;

  static Future<RagEmbeddingFiles> inspect(
    Directory root,
    String configured, {
    Future<String> Function()? manifestLoader,
  }) async {
    final managed = p.join(root.path, 'models', 'embedding');
    if (configured.isNotEmpty &&
        !p.isWithin(managed, configured) &&
        await File(p.join(configured, 'config.json')).exists() &&
        (await File(p.join(configured, 'model.safetensors')).exists() ||
            await File(
              p.join(configured, 'model.safetensors.index.json'),
            ).exists())) {
      return RagEmbeddingFiles(path: configured);
    }
    if (!await Directory(managed).exists()) {
      return const RagEmbeddingFiles();
    }
    final spec = _embeddingManifest(
      await (manifestLoader ?? _loadModelManifest)(),
    );
    final directory = _modelDirectory(root, spec['revision'] as String);
    if (!await directory.exists()) return const RagEmbeddingFiles();
    final files = (spec['files'] as List).cast<Map>();
    if (await File(p.join(directory.path, 'model-receipt.json')).exists()) {
      var complete = true;
      for (final file in files) {
        final target = File(p.join(directory.path, file['path'] as String));
        if (!await target.exists() || await target.length() != file['bytes']) {
          complete = false;
          break;
        }
      }
      if (complete) return RagEmbeddingFiles(path: directory.path);
    }
    return RagEmbeddingFiles(
      partial: await directory
          .list(recursive: true, followLinks: false)
          .any(
            (file) =>
                file is File && p.basename(file.path) != 'model-receipt.json',
          ),
    );
  }
}

Future<String> _loadModelManifest() =>
    rootBundle.loadString('assets/rag/model_manifest.json');

Map _embeddingManifest(String contents) {
  final manifest = jsonDecode(contents) as Map;
  if (manifest['version'] != 1) throw const RagException('model_integrity');
  final spec = (manifest['models'] as List).cast<Map>().singleWhere(
    (model) => model['id'] == 'embedding',
  );
  if (spec['repository'] != 'google/embeddinggemma-2' ||
      !RegExp(r'^[0-9a-f]{40}$').hasMatch(spec['revision'] as String)) {
    throw const RagException('model_integrity');
  }
  return spec;
}

Directory _modelDirectory(Directory root, String revision) =>
    Directory(p.join(root.path, 'models', 'embedding', revision));

/// Pinned official model files, streamed to disk. Never writes selected external
/// model folders; only publishes a managed path after every file is verified.
class RagModelDownloader {
  RagModelDownloader(
    this.root, {
    Dio? dio,
    String? proxyAddress,
    Future<String> Function()? manifestLoader,
    Uri Function(String, String, String)? fileUri,
  }) : _dio =
           dio ??
           (Dio(BaseOptions(connectTimeout: const Duration(seconds: 20)))
             ..httpClientAdapter = ProxyService.httpAdapter(proxyAddress)),
       _manifestLoader = manifestLoader ?? _loadModelManifest,
       _fileUri =
           fileUri ??
           ((repo, revision, path) =>
               Uri.https('huggingface.co', '/$repo/resolve/$revision/$path'));
  final Directory root;
  final Dio _dio;
  final Future<String> Function() _manifestLoader;
  final Uri Function(String, String, String) _fileUri;
  final _cancel = CancelToken();
  void cancel() => _cancel.cancel();
  void dispose() {
    cancel();
    _dio.close(force: true);
  }

  void _check() {
    if (_cancel.isCancelled) throw const RagException('cancelled');
  }

  Future<String> _hash(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();
  Future<bool> _valid(File file, Map<String, dynamic> spec) async =>
      await file.exists() &&
      await file.length() == spec['bytes'] &&
      await _hash(file) == spec['sha256'];

  Future<String> install(
    String kind,
    void Function(RagModelDownloadProgress) progress,
  ) async {
    if (kind != 'embedding') {
      throw const RagException('models_missing');
    }
    final spec = _embeddingManifest(await _manifestLoader());
    final repo = spec['repository'] as String;
    final revision = spec['revision'] as String;
    final files = (spec['files'] as List)
        .map((f) => (f as Map).cast<String, dynamic>())
        .toList();
    for (final f in files) {
      final name = f['path'] as String;
      if (name.isEmpty ||
          p.posix.isAbsolute(name) ||
          name.contains('\\') ||
          name.contains(':') ||
          name.split('/').any((s) => s == '..' || s == '.' || s.isEmpty) ||
          f['bytes'] is! int ||
          (f['bytes'] as int) < 0 ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(f['sha256'] as String)) {
        throw const RagException('model_integrity');
      }
    }
    if (files.map((f) => f['path']).toSet().length != files.length) {
      throw const RagException('model_integrity');
    }
    final directory = _modelDirectory(root, revision);
    await directory.create(recursive: true);
    final safeRoot = await directory.resolveSymbolicLinks();
    final total = files.fold<int>(0, (n, f) => n + (f['bytes'] as int));
    final transfer = Stopwatch();
    var received = 0;
    var completed = 0;
    for (final file in files) {
      _check();
      final target = File(p.join(directory.path, file['path'] as String));
      await target.parent.create(recursive: true);
      if (!p.isWithin(safeRoot, await target.parent.resolveSymbolicLinks()) &&
          !p.equals(safeRoot, await target.parent.resolveSymbolicLinks())) {
        throw const RagException('model_integrity');
      }
      if (await FileSystemEntity.type(target.path, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const RagException('model_integrity');
      }
      final bytes = file['bytes'] as int;
      if (!await _valid(target, file)) {
        final partial = File('${target.path}.part');
        if (await FileSystemEntity.type(partial.path, followLinks: false) ==
            FileSystemEntityType.link) {
          throw const RagException('model_integrity');
        }
        void onChunk(int count, int offset) {
          transfer.start();
          received += count;
          final millis = transfer.elapsedMilliseconds;
          progress(
            RagModelDownloadProgress(
              completed + offset,
              total,
              bytesPerSecond: millis >= 500
                  ? (received * 1000 / millis).round()
                  : 0,
            ),
          );
        }

        final uri = _fileUri(repo, revision, file['path'] as String);
        try {
          await _downloadFile(uri, partial, file, onChunk);
        } catch (error) {
          _check();
          if (!_retryable(error)) rethrow;
          await _downloadFile(uri, partial, file, onChunk);
        }
        _check();
        progress(
          RagModelDownloadProgress(completed + bytes, total, checking: true),
        );
        if (!await _valid(partial, file)) {
          if (await partial.exists()) await partial.delete();
          throw const RagException('model_integrity');
        }
        _check();
        await partial.rename(target.path);
      }
      completed += bytes;
      progress(RagModelDownloadProgress(completed, total));
    }
    _check();
    await File(p.join(directory.path, 'model-receipt.json')).writeAsString(
      jsonEncode({
        'version': 1,
        'repository': repo,
        'revision': revision,
        'files': files,
      }),
      flush: true,
    );
    return directory.path;
  }

  bool _retryable(Object error) => switch (error) {
    SocketException() || HttpException() || HandshakeException() => true,
    DioException(:final type, :final response, :final error) => switch (type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      DioExceptionType.badResponse => (response?.statusCode ?? 0) >= 500,
      DioExceptionType.unknown
          when error is SocketException ||
              error is HttpException ||
              error is HandshakeException =>
        true,
      _ => false,
    },
    _ => false,
  };

  Future<void> _downloadFile(
    Uri uri,
    File partial,
    Map<String, dynamic> file,
    void Function(int count, int offset) onChunk,
  ) async {
    _check();
    final bytes = file['bytes'] as int;
    var offset = await partial.exists() ? await partial.length() : 0;
    if (offset > bytes || (offset == bytes && !await _valid(partial, file))) {
      if (await partial.exists()) await partial.delete();
      offset = 0;
    }
    if (offset == bytes) return;

    final response = await _dio.get<ResponseBody>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.stream,
        headers: {if (offset > 0) 'Range': 'bytes=$offset-'},
        receiveTimeout: const Duration(minutes: 2),
      ),
      cancelToken: _cancel,
    );
    if (response.statusCode == 206) {
      final range = response.headers.value('content-range');
      final match = RegExp(
        r'^bytes (\d+)-(\d+)/(\d+)$',
      ).firstMatch(range ?? '');
      if (match == null ||
          int.parse(match[1]!) != offset ||
          int.parse(match[3]!) != bytes) {
        throw const RagException('model_integrity');
      }
    } else if (response.statusCode == 200) {
      offset = 0;
    } else {
      throw const RagException('model_download_failed');
    }
    final sink = partial.openWrite(
      mode: offset == 0 ? FileMode.write : FileMode.append,
    );
    try {
      await for (final chunk in response.data!.stream) {
        _check();
        offset += chunk.length;
        if (offset > bytes) throw const RagException('model_integrity');
        sink.add(chunk);
        onChunk(chunk.length, offset);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (offset < bytes) throw const HttpException('Incomplete model response');
  }
}
