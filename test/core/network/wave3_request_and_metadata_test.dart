import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/model_spec.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/enums/quality_tag_preset.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/network/request_builders/nai_image_request_builder.dart';
import 'package:nai_launcher/core/services/effective_vibe_references.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/core/utils/nai_api_utils.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';
import 'package:nai_launcher/data/services/token_refresh_service.dart';
import 'package:nai_launcher/presentation/screens/generation/services/generation_save_service.dart';
import 'package:nai_launcher/presentation/wiring/style_lab_wiring.dart';

Uint8List _pngBytes({int width = 8, int height = 8, int r = 32}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, 64, 128));
  return Uint8List.fromList(img.encodePng(image));
}

Future<String> _failEncode(
  Uint8List image, {
  required String model,
  double informationExtracted = 1.0,
}) async {
  throw StateError('Should not encode for $model');
}

Uint8List _encodeUtf16(String text, Endian endian, {bool bom = false}) {
  final units = text.codeUnits;
  final out = BytesBuilder(copy: false);
  if (bom) {
    if (endian == Endian.big) {
      out.add(const [0xFE, 0xFF]);
    } else {
      out.add(const [0xFF, 0xFE]);
    }
  }
  final data = ByteData(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    data.setUint16(i * 2, units[i], endian);
  }
  out.add(data.buffer.asUint8List());
  return out.toBytes();
}

Uint8List _buildExifTiffWithUserComment(
  Uint8List? userComment, {
  required Endian byteOrder,
}) {
  // Header(8) + IFD0(2 + 12 + 4 = 18) + ExifIFD(2 + 12 + 4 = 18) + value
  const ifd0Offset = 8;
  const exifIfdOffset = 26;
  const dataOffset = 44;

  final out = BytesBuilder(copy: false);
  // TIFF magic header
  out.add(byteOrder == Endian.little ? [0x49, 0x49] : [0x4D, 0x4D]);
  final header = ByteData(6);
  header.setUint16(0, 42, byteOrder);
  header.setUint32(2, ifd0Offset, byteOrder);
  out.add(header.buffer.asUint8List());

  // IFD0 with 1 entry: ExifIFD pointer (0x8769)
  final ifd0 = ByteData(18);
  ifd0.setUint16(0, 1, byteOrder);
  ifd0.setUint16(2, 0x8769, byteOrder);
  ifd0.setUint16(4, 4, byteOrder); // LONG
  ifd0.setUint32(6, 1, byteOrder);
  ifd0.setUint32(10, exifIfdOffset, byteOrder);
  ifd0.setUint32(14, 0, byteOrder);
  out.add(ifd0.buffer.asUint8List());

  final payload = userComment ?? Uint8List(0);
  final exifIfd = ByteData(18);
  exifIfd.setUint16(0, payload.isEmpty ? 0 : 1, byteOrder);
  if (payload.isNotEmpty) {
    exifIfd.setUint16(2, 0x9286, byteOrder); // UserComment
    exifIfd.setUint16(4, 7, byteOrder); // UNDEFINED
    exifIfd.setUint32(6, payload.length, byteOrder);
    exifIfd.setUint32(10, dataOffset, byteOrder);
  }
  exifIfd.setUint32(14, 0, byteOrder);
  out.add(exifIfd.buffer.asUint8List());

  if (payload.isNotEmpty) {
    out.add(payload);
  }
  return out.toBytes();
}

Uint8List _wrapJpegWithExif(Uint8List tiff) {
  final jpeg = img.encodeJpg(img.Image(width: 4, height: 4));
  final app1Payload = BytesBuilder(copy: false)
    ..add(const [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]) // "Exif\0\0"
    ..add(tiff);
  final payloadBytes = app1Payload.toBytes();
  final segmentLength = payloadBytes.length + 2;
  final out = BytesBuilder(copy: false)
    ..add(const [0xFF, 0xD8]) // SOI
    ..add(const [0xFF, 0xE1]) // APP1
    ..add([(segmentLength >> 8) & 0xFF, segmentLength & 0xFF])
    ..add(payloadBytes)
    ..add(jpeg.sublist(2)); // Rest of JPEG after SOI
  return out.toBytes();
}

Uint8List _wrapWebpWithExif(Uint8List tiff) {
  final exifChunkSize = tiff.length;
  final pad = exifChunkSize.isOdd ? 1 : 0;
  final body = BytesBuilder(copy: false)
    ..add(ascii.encode('WEBP'))
    ..add(ascii.encode('EXIF'));
  final sizeBytes = ByteData(4)..setUint32(0, exifChunkSize, Endian.little);
  body.add(sizeBytes.buffer.asUint8List());
  body.add(tiff);
  if (pad == 1) body.addByte(0);
  final bodyBytes = body.toBytes();
  final riff = BytesBuilder(copy: false)..add(ascii.encode('RIFF'));
  final riffSize = ByteData(4)..setUint32(0, bodyBytes.length, Endian.little);
  riff.add(riffSize.buffer.asUint8List());
  riff.add(bodyBytes);
  return riff.toBytes();
}

class _FakeSecureStorage extends SecureStorageService {
  String? token = 'old-token';
  int revision = 1;

  @override
  int get authRevision => revision;

  @override
  Future<String?> getAccessToken() async => token;
}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this.initial);
  final AuthState initial;
  int logoutCalls = 0;

  @override
  AuthState build() => initial;

  @override
  Future<void> logout({
    AuthErrorCode? errorCode,
    int? httpStatusCode,
    bool generationRequestRejected = false,
  }) async {
    logoutCalls++;
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}

class _FakeTokenRefreshService extends TokenRefreshService {
  _FakeTokenRefreshService(this._storage, {this.succeed = true});
  final _FakeSecureStorage _storage;
  final bool succeed;
  int calls = 0;

  @override
  void build() {}

  @override
  Future<bool> refreshCurrentToken() async {
    calls++;
    if (succeed) {
      _storage.token = 'fresh-token';
    }
    return succeed;
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  final receivedAuth = <String?>[];
  final receivedContentTypes = <String?>[];
  final receivedBodies = <List<int>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    receivedAuth.add(options.headers['Authorization']?.toString());
    receivedContentTypes.add(options.headers['content-type']?.toString());
    final bytes = requestStream == null
        ? const <int>[]
        : await requestStream.expand((chunk) => chunk).toList();
    receivedBodies.add(bytes);
    if (receivedAuth.length == 1) {
      return ResponseBody.fromString('unauthorized', 401);
    }
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}

class _CapturingErrorHandler extends ErrorInterceptorHandler {
  int nextCalls = 0;
  int resolveCalls = 0;
  int rejectCalls = 0;

  @override
  void next(DioException err) {
    nextCalls++;
  }

  @override
  void resolve(Response response) {
    resolveCalls++;
  }

  @override
  void reject(DioException err, [bool callFollowingErrorInterceptor = false]) {
    rejectCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('B16 model downgrade limits', () {
    test(
      'V5 -> V4.5 preserves draft while clamping request strength and rejecting over-limit characters',
      () async {
        final refImage = NAIApiUtils.markNormalizedPreciseReferencePng(
          _pngBytes(),
        );
        final sevenChars = [
          for (var i = 0; i < 7; i++) CharacterPrompt(prompt: 'char $i'),
        ];
        final v5Params = ImageParams(
          model: ImageModels.animeDiffusionV5Full,
          characters: sevenChars,
          preciseReferences: [
            PreciseReference(
              image: refImage,
              type: PreciseRefType.character,
              strength: 4.5,
            ),
          ],
        );

        // V5 allows 7 characters and strength 4.5.
        expect(v5Params.hasOverLimitCharacters, isFalse);
        expect(v5Params.hasOverLimitPreciseStrength, isFalse);
        final v5Build = await NAIImageRequestBuilder(
          params: v5Params,
          encodeVibe: _failEncode,
        ).build(sampler: Samplers.kEulerAncestral);
        expect(v5Build.requestParameters['characterPrompts'], hasLength(7));
        expect(
          v5Build.requestParameters['director_reference_strength_values'],
          [4.5],
        );

        // Downgrade to V4.5 Full: draft keeps 7 characters and 4.5 strength.
        final downgraded = v5Params.copyWith(
          model: ImageModels.animeDiffusionV45Full,
        );
        expect(downgraded.characters, hasLength(7));
        expect(downgraded.preciseReferences.single.strength, 4.5);
        expect(downgraded.hasOverLimitCharacters, isTrue);
        expect(downgraded.overLimitCharacterCount, 1);
        expect(downgraded.hasOverLimitPreciseStrength, isTrue);
        expect(downgraded.effectiveCharactersForRequest, hasLength(6));
        expect(
          downgraded.effectivePreciseReferencesForRequest.single.strength,
          1.0,
        );

        // Never silently drops character #7 when building V4.5 request.
        await expectLater(
          () => NAIImageRequestBuilder(
            params: downgraded,
            encodeVibe: _failEncode,
          ).build(sampler: Samplers.kEulerAncestral),
          throwsStateError,
        );

        // With <=6 characters, V4.5 sends clamped strength 1.0 (not 4.5).
        final trimmed = downgraded.copyWith(
          characters: sevenChars.take(6).toList(),
        );
        final v45Build = await NAIImageRequestBuilder(
          params: trimmed,
          encodeVibe: _failEncode,
        ).build(sampler: Samplers.kEulerAncestral);
        expect(v45Build.requestParameters['characterPrompts'], hasLength(6));
        expect(
          v45Build.requestParameters['director_reference_strength_values'],
          [1.0],
        );
      },
    );
  });

  group('B17 reference capability and cross-model gating', () {
    test(
      'V3 disables vibe transfer in model spec and request projection',
      () async {
        final spec = ModelSpecs.of(ImageModels.animeDiffusionV3);
        expect(spec.vibetransfer, isFalse);
        expect(spec.encodedVibes, isFalse);

        final params = ImageParams(
          model: ImageModels.animeDiffusionV3,
          vibeReferencesV4: [
            VibeReference(
              displayName: 'legacy',
              vibeEncoding: '',
              rawImageData: _pngBytes(),
            ),
          ],
        );
        expect(effectiveVibeReferences(params, spec), isEmpty);

        final built = await NAIImageRequestBuilder(
          params: params,
          encodeVibe: _failEncode,
        ).build(sampler: Samplers.kEulerAncestral);
        expect(
          built.requestParameters.containsKey('reference_image_multiple'),
          isFalse,
        );
      },
    );

    test(
      'cross-model vibe without raw image is never sent on stream or normal requests',
      () async {
        const v4Only = VibeReference(
          displayName: 'v4-only',
          vibeEncoding: 'v4-encoded-bytes',
          encodingModel: ImageModels.animeDiffusionV4Full,
        );
        expect(
          v4Only.isEncodingCompatibleWithModel(
            ImageModels.animeDiffusionV45Full,
          ),
          isFalse,
        );
        expect(
          v4Only.isUsableForModel(ImageModels.animeDiffusionV45Full),
          isFalse,
        );

        const params = ImageParams(
          model: ImageModels.animeDiffusionV45Full,
          vibeReferencesV4: [v4Only],
        );
        expect(effectiveVibeReferences(params, params.modelSpec), isEmpty);

        for (final isStream in [false, true]) {
          final built = await NAIImageRequestBuilder(
            params: params,
            encodeVibe: _failEncode,
          ).build(sampler: Samplers.kEulerAncestral, isStream: isStream);
          expect(
            built.requestParameters.containsKey('reference_image_multiple'),
            isFalse,
            reason: 'isStream=$isStream',
          );
        }
      },
    );

    test(
      'cross-model vibe with raw image re-encodes for target model',
      () async {
        final raw = _pngBytes();
        final v4WithRaw = VibeReference(
          displayName: 'v4-raw',
          vibeEncoding: 'old-v4-encoding',
          encodingModel: ImageModels.animeDiffusionV4Full,
          rawImageData: raw,
        );
        expect(
          v4WithRaw.isUsableForModel(ImageModels.animeDiffusionV45Full),
          isTrue,
        );
        expect(
          v4WithRaw.needsEncodingForModel(ImageModels.animeDiffusionV45Full),
          isTrue,
        );

        final params = ImageParams(
          model: ImageModels.animeDiffusionV45Full,
          vibeReferencesV4: [v4WithRaw],
        );
        expect(effectiveVibeReferences(params, params.modelSpec), hasLength(1));

        for (final isStream in [false, true]) {
          var encodedModel = '';
          final built = await NAIImageRequestBuilder(
            params: params,
            encodeVibe:
                (bytes, {required model, informationExtracted = 1.0}) async {
                  encodedModel = model;
                  return 'fresh-v45-encoding';
                },
          ).build(sampler: Samplers.kEulerAncestral, isStream: isStream);
          expect(encodedModel, ImageModels.animeDiffusionV45Full);
          expect(built.requestParameters['reference_image_multiple'], [
            'fresh-v45-encoding',
          ], reason: 'isStream=$isStream');
        }
      },
    );
  });

  group('B18 unified sampler mapping', () {
    test(
      'normal and stream requests serialize identical sampler fields',
      () async {
        final cases = <(String model, String input, String expected)>[
          (ImageModels.animeDiffusionV3, Samplers.ddim, Samplers.ddimV3),
          (
            ImageModels.animeDiffusionV45Full,
            Samplers.ddim,
            Samplers.kEulerAncestral,
          ),
          (
            ImageModels.animeDiffusionV45Full,
            Samplers.ddimV3,
            Samplers.kEulerAncestral,
          ),
          (
            ImageModels.animeDiffusionV5FullMedium,
            Samplers.ddim,
            Samplers.kEulerAncestral,
          ),
          (ImageModels.animeFull, Samplers.ddim, Samplers.ddim),
        ];
        for (final (model, input, expected) in cases) {
          final params = ImageParams(model: model, sampler: input);
          final normal = await NAIImageRequestBuilder(
            params: params,
            encodeVibe: _failEncode,
          ).build(sampler: input, isStream: false);
          final stream = await NAIImageRequestBuilder(
            params: params,
            encodeVibe: _failEncode,
          ).build(sampler: input, isStream: true);
          expect(normal.requestParameters['sampler'], expected, reason: model);
          expect(stream.requestParameters['sampler'], expected, reason: model);
        }
      },
    );
  });

  group('B21 explicit 401 refresh and safe FormData retry', () {
    test(
      'explicit 401 on multipart FormData refreshes once and retries cloned body with intact image and mask',
      () async {
        final storage = _FakeSecureStorage();
        final auth = _FakeAuthNotifier(
          const AuthState(status: AuthStatus.authenticated, accountId: 'acc-1'),
        );
        final refresh = _FakeTokenRefreshService(storage, succeed: true);
        final container = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(storage),
            authNotifierProvider.overrideWith(() => auth),
            tokenRefreshServiceProvider.overrideWith(() => refresh),
          ],
        );
        addTearDown(container.dispose);

        // Fully isolated in-memory adapter verifying exact multipart wire bytes
        // on both the initial 401 and the cloned retry request.
        final adapter = _RecordingAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        container.read(
          Provider((ref) {
            dio.interceptors.add(
              AuthInterceptor(ref, retryAdapterFactory: (_) => adapter),
            );
            return ref;
          }),
        );

        final imageBytes = _pngBytes(r: 99);
        final maskBytes = _pngBytes(r: 200);
        final form = FormData.fromMap({
          'image': MultipartFile.fromBytes(
            imageBytes,
            filename: 'blob',
            contentType: DioMediaType.parse('image/png'),
          ),
          'mask': MultipartFile.fromBytes(
            maskBytes,
            filename: 'blob',
            contentType: DioMediaType.parse('image/png'),
          ),
          'request': MultipartFile.fromString(
            '{"action":"infill"}',
            filename: 'blob',
            contentType: DioMediaType.parse('application/json'),
          ),
        });

        final response = await dio.post<String>(
          'https://example.invalid${ApiConstants.generateImageEndpoint}',
          data: form,
        );
        expect(response.statusCode, 200);
        expect(refresh.calls, 1);
        expect(adapter.receivedAuth, [
          'Bearer old-token',
          'Bearer fresh-token',
        ]);
        expect(adapter.receivedContentTypes, hasLength(2));
        expect(
          adapter.receivedContentTypes[1],
          adapter.receivedContentTypes[0],
        );
        expect(adapter.receivedBodies, hasLength(2));
        expect(
          adapter.receivedBodies[1].length,
          adapter.receivedBodies[0].length,
        );
        expect(adapter.receivedBodies[1], adapter.receivedBodies[0]);
        dio.close();
      },
    );

    test(
      'non-401 connection error and cancelled 401 do not refresh or retry',
      () async {
        final storage = _FakeSecureStorage();
        final auth = _FakeAuthNotifier(
          const AuthState(status: AuthStatus.authenticated, accountId: 'acc-1'),
        );
        final refresh = _FakeTokenRefreshService(storage, succeed: true);
        final container = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(storage),
            authNotifierProvider.overrideWith(() => auth),
            tokenRefreshServiceProvider.overrideWith(() => refresh),
          ],
        );
        addTearDown(container.dispose);

        final interceptor = container.read(
          Provider((ref) => AuthInterceptor(ref)),
        );
        final req = RequestOptions(
          path: ApiConstants.generateImageEndpoint,
          extra: const {'nai.authSessionRevision': 1},
          data: Stream<List<int>>.fromIterable([
            [1, 2, 3],
          ]),
        );

        // Connection error must pass through without refresh.
        final connHandler = _CapturingErrorHandler();
        interceptor.onError(
          DioException(
            requestOptions: req,
            type: DioExceptionType.connectionError,
            response: Response(requestOptions: req, statusCode: 401),
          ),
          connHandler,
        );
        await Future<void>.delayed(Duration.zero);
        expect(connHandler.nextCalls, 1);
        expect(connHandler.resolveCalls, 0);
        expect(refresh.calls, 0);

        // Raw non-replayable Stream on 401 must NOT refresh or blind-retry.
        final streamHandler = _CapturingErrorHandler();
        interceptor.onError(
          DioException(
            requestOptions: req,
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: req, statusCode: 401),
          ),
          streamHandler,
        );
        await Future<void>.delayed(Duration.zero);
        expect(streamHandler.nextCalls, 1);
        expect(streamHandler.resolveCalls, 0);
        expect(refresh.calls, 0);

        // Cancelled 401 must NOT refresh or retry.
        final cancelledToken = CancelToken()..cancel('user cancelled');
        final cancelledReq = RequestOptions(
          path: ApiConstants.generateImageEndpoint,
          cancelToken: cancelledToken,
          extra: const {'nai.authSessionRevision': 1},
          data: {'input': 'test'},
        );
        final cancelHandler = _CapturingErrorHandler();
        interceptor.onError(
          DioException(
            requestOptions: cancelledReq,
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: cancelledReq, statusCode: 401),
          ),
          cancelHandler,
        );
        await Future<void>.delayed(Duration.zero);
        expect(cancelHandler.nextCalls, 1);
        expect(cancelHandler.resolveCalls, 0);
        expect(refresh.calls, 0);
      },
    );
  });

  group('C28 EXIF UserComment UTF-16 decoding', () {
    final payloadJson = jsonEncode({'prompt': 'utf16 test', 'seed': 73737});

    test('decodes JPEG UTF-16BE and UTF-16LE with and without BOM', () {
      for (final (endian, bom) in [
        (Endian.big, false),
        (Endian.big, true),
        (Endian.little, false),
        (Endian.little, true),
      ]) {
        final comment = BytesBuilder(copy: false)
          ..add(ascii.encode('UNICODE\x00'))
          ..add(_encodeUtf16(payloadJson, endian, bom: bom))
          ..add(const [0, 0]);
        final jpeg = _wrapJpegWithExif(
          _buildExifTiffWithUserComment(comment.toBytes(), byteOrder: endian),
        );
        final parsed = UnifiedMetadataParser.parseFromImageBytes(jpeg);
        expect(
          parsed.success,
          isTrue,
          reason: 'JPEG endian=$endian bom=$bom err=${parsed.errorMessage}',
        );
        expect(parsed.metadata?.seed, 73737);
        expect(parsed.metadata?.prompt, 'utf16 test');
      }
    });

    test(
      'decodes WebP UTF-16LE and ASCII control, rejects no-comment control',
      () {
        final utf16Comment = BytesBuilder(copy: false)
          ..add(ascii.encode('UNICODE\x00'))
          ..add(_encodeUtf16(payloadJson, Endian.little, bom: false));
        final webpUtf16 = _wrapWebpWithExif(
          _buildExifTiffWithUserComment(
            utf16Comment.toBytes(),
            byteOrder: Endian.little,
          ),
        );
        final parsedUtf16 = UnifiedMetadataParser.parseFromImageBytes(
          webpUtf16,
        );
        expect(parsedUtf16.success, isTrue, reason: parsedUtf16.errorMessage);
        expect(parsedUtf16.metadata?.seed, 73737);

        final asciiComment = BytesBuilder(copy: false)
          ..add(ascii.encode('ASCII\x00\x00\x00'))
          ..add(utf8.encode(payloadJson));
        final webpAscii = _wrapWebpWithExif(
          _buildExifTiffWithUserComment(
            asciiComment.toBytes(),
            byteOrder: Endian.little,
          ),
        );
        final parsedAscii = UnifiedMetadataParser.parseFromImageBytes(
          webpAscii,
        );
        expect(parsedAscii.success, isTrue);
        expect(parsedAscii.metadata?.seed, 73737);

        final emptyWebp = _wrapWebpWithExif(
          _buildExifTiffWithUserComment(null, byteOrder: Endian.little),
        );
        expect(
          UnifiedMetadataParser.parseFromImageBytes(emptyWebp).success,
          isFalse,
        );
      },
    );
  });

  group('C29 pure-pixel Style Lab save reconstructs full recipe', () {
    test(
      'round-trips characters, coords, precise references, presets and model options',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('wave3_c29_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final rawPng = _pngBytes(width: 64, height: 64, r: 77);
        final refPng = _pngBytes(width: 32, height: 32, r: 150);
        final scene = StyleScene(
          ImageParams(
            model: ImageModels.animeDiffusionV5Full,
            prompt: 'master scene',
            negativePrompt: 'lowres',
            width: 832,
            height: 1216,
            steps: 24,
            scale: 6.5,
            sampler: Samplers.kEuler,
            useCoords: true,
            furryMode: true,
            transparentBackground: true,
            qualityToggle: true,
            qualityTagPreset: QualityTagPreset.light,
            ucPreset: 1,
            characters: const [
              CharacterPrompt(
                prompt: '1girl, red hair',
                negativePrompt: 'bad hands',
                positionX: 0.25,
                positionY: 0.75,
              ),
            ],
            preciseReferences: [
              PreciseReference(
                image: refPng,
                type: PreciseRefType.character,
                strength: 1.8,
                fidelity: 0.65,
              ),
            ],
          ),
        );
        final frame = StyleFrame(
          StyleSignal(const [], StyleMode.auto, StyleRoute.values.first),
          scene,
          StyleImage.memory(rawPng),
          424242,
          'master scene, artist:example',
        );

        final detail = buildStyleLabSaveDetail(frame, rawPng);
        final savedPath = await GenerationSaveService.saveToDirectory(
          detail,
          rootPath: tempDir.path,
        );
        final parsed = UnifiedMetadataParser.parseFromFile(savedPath);
        expect(parsed.success, isTrue, reason: parsed.errorMessage);
        final m = parsed.metadata!;
        expect(m.seed, 424242);
        expect(m.steps, 24);
        expect(m.scale, 6.5);
        expect(m.characterUseCoords, isTrue);
        expect(m.characterPrompts, ['1girl, red hair']);
        expect(m.characterNegativePrompts, ['bad hands']);
        expect(m.characterInfos.single.centerX, 0.25);
        expect(m.characterInfos.single.centerY, 0.75);
        expect(m.preciseReferenceImages, hasLength(1));
        expect(m.preciseReferenceStrengths, [1.8]);
        // V5 does not support characterReferenceFidelity (spec projects it to 1.0),
        // while preserving V5 strength 1.8, Light preset, furry & transparent flags.
        expect(m.preciseReferenceFidelities, [1.0]);
        expect(
          m.qualityTagHint,
          QualityTags.toTagHintValue(QualityTagPreset.light),
        );
        expect(m.rawJson, contains('"furry_mode":true'));
        expect(m.rawJson, contains('"tag_hint_transparent_background":true'));

        // V4.5 supports fidelity (0.65 round-trips verbatim).
        final v45Scene = StyleScene(
          ImageParams(
            model: ImageModels.animeDiffusionV45Full,
            prompt: 'v45 scene',
            negativePrompt: 'lowres',
            width: 832,
            height: 1216,
            steps: 24,
            scale: 6.5,
            sampler: Samplers.kEuler,
            useCoords: true,
            characters: const [
              CharacterPrompt(
                prompt: '1girl, red hair',
                negativePrompt: 'bad hands',
                positionX: 0.25,
                positionY: 0.75,
              ),
            ],
            preciseReferences: [
              PreciseReference(
                image: refPng,
                type: PreciseRefType.character,
                strength: 0.85,
                fidelity: 0.65,
              ),
            ],
          ),
        );
        final v45Frame = StyleFrame(
          StyleSignal(const [], StyleMode.auto, StyleRoute.values.first),
          v45Scene,
          StyleImage.memory(rawPng),
          515151,
          'v45 scene',
        );
        final v45Path = await GenerationSaveService.saveToDirectory(
          buildStyleLabSaveDetail(v45Frame, rawPng),
          rootPath: tempDir.path,
        );
        final v45Parsed = UnifiedMetadataParser.parseFromFile(v45Path);
        expect(v45Parsed.success, isTrue, reason: v45Parsed.errorMessage);
        final v45m = v45Parsed.metadata!;
        expect(v45m.seed, 515151);
        expect(v45m.characterUseCoords, isTrue);
        expect(v45m.preciseReferenceStrengths, [0.85]);
        expect(v45m.preciseReferenceFidelities, [closeTo(0.65, 1e-6)]);
      },
    );
  });

  group('C31 StyleBookStore managed media orphan reclamation', () {
    test(
      'reclaims unreferenced managed copies after restart while protecting shared and foreign files',
      () async {
        final dir = await Directory.systemTemp.createTemp('wave3_c31_');
        addTearDown(() async {
          if (await dir.exists()) {
            await dir.delete(recursive: true);
          }
        });

        final foreign = File('${dir.path}/user_original.png');
        await foreign.writeAsBytes([1, 2, 3, 4]);

        final sharedBytes = _pngBytes(r: 10);
        final oldSourceBytes = _pngBytes(r: 20);
        final oldVibeBytes = _pngBytes(r: 30);
        final oldCoverBytes = _pngBytes(r: 40);
        final newSourceBytes = _pngBytes(r: 50);
        final newCoverBytes = _pngBytes(r: 60);

        final lib = StyleLibrary('main')
          ..cover = StyleCover.custom
          ..background = StyleImage.memory(oldCoverBytes);
        final oldCoverId = lib.background!.id;
        final scene1 = StyleScene(
          ImageParams(
            sourceImage: oldSourceBytes,
            preciseReferences: [
              PreciseReference(
                image: sharedBytes,
                type: PreciseRefType.character,
              ),
            ],
            vibeReferencesV4: [
              VibeReference(
                displayName: 'vibe',
                vibeEncoding: '',
                rawImageData: oldVibeBytes,
              ),
            ],
          ),
        );
        final book1 = StyleBook([lib], lib, scene: scene1);
        final store1 = StyleBookStore(dir);
        await store1.save(book1);

        final loaded1 = await store1.load('main');
        final manifest1 =
            jsonDecode(await File('${dir.path}/book.json').readAsString())
                as Map<String, dynamic>;
        final sceneJson1 = (manifest1['scenes'] as List).single as Map;
        final oldSourceId = sceneJson1['source'] as String;
        final sharedId =
            ((sceneJson1['precise'] as List).single as Map)['image'] as String;
        final oldVibeId =
            ((sceneJson1['vibes'] as List).single as Map)['raw'] as String;

        // Replace source, remove vibe, replace cover, KEEP shared image in precise ref.
        loaded1.active.background = StyleImage.memory(newCoverBytes);
        loaded1.scene = StyleScene(
          loaded1.scene.params.copyWith(
            sourceImage: newSourceBytes,
            vibeReferencesV4: const [],
          ),
        );
        await store1.save(loaded1);

        // Restart store and run session cleanup.
        final restarted = StyleBookStore(dir);
        await restarted.beginSession();

        expect(await File('${dir.path}/$oldSourceId.bin').exists(), isFalse);
        expect(await File('${dir.path}/$oldVibeId.bin').exists(), isFalse);
        expect(await File('${dir.path}/$oldCoverId.bin').exists(), isFalse);
        expect(await File('${dir.path}/$sharedId.bin').exists(), isTrue);
        expect(await foreign.exists(), isTrue);
      },
    );
  });
}
