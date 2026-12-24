import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path/path.dart' as p;

import '../../core/services/desktop_app_shutdown_service.dart';
import '../../core/utils/app_logger.dart';
import '../models/text_studio/text_studio_models.dart';
import '../models/game_project.dart';
import 'text_studio_storage_service.dart';

/// 底层音频混音后端契约（生产环境走 SoLoud 四总线，测试环境自动走无声替身）。
abstract class TextSoundscapeBackend {
  Future<bool> ensureInitialized();

  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  });

  Future<void> stopBgm({int fadeMs = 1000});

  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  });

  Future<void> updateAmbLayerVolume(
    String id,
    double volume, {
    int fadeMs = 120,
  });

  Future<void> stopAmbLayer(String id, {int fadeMs = 600});

  Future<void> stopAllAmb({int fadeMs = 600});

  Future<void> playSfx({
    required String sourcePath,
    required bool isFilePath,
    double volume = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  });

  /// 预留给未来 TTS 语音总线的直出播报接口（自动复用 4 组空间/滤镜子总线）。
  Future<void> playVoice({
    required String sourcePath,
    required bool isFilePath,
    double volume = 1.0,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  });

  void setBgmBusVolume(double volume);
  void setAmbBusVolume(double volume);
  void setSfxBusVolume(double volume);
  void setVoiceBusVolume(double volume);
  void setMasterMuted(bool muted);

  /// 预留给未来 TTS 的自动闪避钩子（`active=true` 时 200ms 压低 `bgm`/`amb` 总线，结束时 600ms 浮回）。
  void setVoiceDucking(bool active);

  /// 切离故事主会话或最小化窗口时平滑淡出暂停故事声场，切回时平滑淡入恢复；普通失焦不触发。
  void setSuspended(bool suspended);

  /// 设定集独立试听通道：不干扰故事声场快照，且在离开故事主会话时仍可正常手动试听。
  Future<Duration?> playPreview({
    required String sourcePath,
    required bool isFilePath,
    required bool loop,
    double volume = 0.85,
  });

  Future<void> stopPreview({int fadeMs = 180});

  /// 替换或外部覆写音频文件后清理缓存句柄，确保立即播放新音频；传入空字符串时清空全部本地文件缓存。
  void evictCachedFile(String filePath);

  /// 测算任意本地音频（.ogg / .mp3 / .wav / .flac）或内置声库资源对齐基准响度所需的自动补偿增益（dB）。
  Future<double> measureNormalizeGainDb({
    required String sourcePath,
    required bool isFilePath,
    required bool isAmb,
  });

  Future<void> dispose();
}

/// 测试与无音频硬件降级用无声后端。
class NoopTextSoundscapeBackend implements TextSoundscapeBackend {
  @override
  Future<bool> ensureInitialized() async => true;

  @override
  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {}

  @override
  Future<void> stopBgm({int fadeMs = 1000}) async {}

  @override
  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {}

  @override
  Future<void> updateAmbLayerVolume(
    String id,
    double volume, {
    int fadeMs = 120,
  }) async {}

  @override
  Future<void> stopAmbLayer(String id, {int fadeMs = 600}) async {}

  @override
  Future<void> stopAllAmb({int fadeMs = 600}) async {}

  @override
  Future<void> playSfx({
    required String sourcePath,
    required bool isFilePath,
    double volume = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {}

  @override
  Future<void> playVoice({
    required String sourcePath,
    required bool isFilePath,
    double volume = 1.0,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {}

  @override
  void setBgmBusVolume(double volume) {}

  @override
  void setAmbBusVolume(double volume) {}

  @override
  void setSfxBusVolume(double volume) {}

  @override
  void setVoiceBusVolume(double volume) {}

  @override
  void setMasterMuted(bool muted) {}

  @override
  void setVoiceDucking(bool active) {}

  @override
  void setSuspended(bool suspended) {}

  @override
  Future<Duration?> playPreview({
    required String sourcePath,
    required bool isFilePath,
    required bool loop,
    double volume = 0.85,
  }) async => null;

  @override
  Future<void> stopPreview({int fadeMs = 180}) async {}

  @override
  void evictCachedFile(String filePath) {}

  @override
  Future<double> measureNormalizeGainDb({
    required String sourcePath,
    required bool isFilePath,
    required bool isAmb,
  }) async => 0.0;

  @override
  Future<void> dispose() async {}
}

class _ActiveBgmVoice {
  _ActiveBgmVoice({
    required this.id,
    required this.sourcePath,
    required this.sourceEpoch,
    required this.handle,
    required this.volume,
    required this.gainMultiplier,
  });

  final String id;
  final String sourcePath;
  final int sourceEpoch;
  final SoundHandle handle;
  double volume;
  double gainMultiplier;
}

class _ActiveAmbVoice {
  _ActiveAmbVoice({
    required this.id,
    required this.sourcePath,
    required this.sourceEpoch,
    required this.handle,
    required this.filter,
    required this.pan,
    required this.pitch,
    required this.volume,
    required this.gainMultiplier,
    required this.startedAt,
  });

  final String id;
  final String sourcePath;
  final int sourceEpoch;
  final SoundHandle handle;
  final TextAudioFilter filter;
  final double pan;
  final double pitch;
  double volume;
  double gainMultiplier;
  final DateTime startedAt;
}

class _BusSlot {
  _BusSlot(this.bus, this.handle);
  final Bus bus;
  final SoundHandle handle;
}

/// 基于 `flutter_soloud` 原生 C++ 引擎的四总线沉浸声场实现：
/// - 4 组逻辑总线：`bgm`（互斥配乐）、`amb`（持续环境音）、`sfx`（瞬发音效）、预留 `voice`（未来 TTS 语音），另设独立试听总线；
/// - 每组逻辑总线预热 4 条 DSP 滤镜发送子总线（`none` / `muffled` / `radio` / `echo`），
///   多发同音源各自独立走不同滤镜互不干扰、零爆音；
/// - 全局主输出启用广播级 Soft Limiter，开放叠轨绝不削波；
/// - 温和软上限 6 轨持续声层（超限时平滑淡出最早一轨）。
class SoLoudTextSoundscapeBackend implements TextSoundscapeBackend {
  /// Independent handles share the source cache and audition bus. Ambient
  /// loops in a game must not overwrite the current RP's mixer state.
  Future<StartTrack?> loadGameTrack(GameTrack track, String path) async {
    if (!await ensureInitialized()) return null;
    final source = await _loadSource(path, isFilePath: true);
    final slot = _previewBus;
    if (source == null || _disposed || slot == null) return null;
    final gain = switch (track) {
      GameTrack.music => _bgmVolume,
      GameTrack.atmosphere => _ambVolume,
      GameTrack.effect => _sfxVolume,
      GameTrack.voice => _voiceVolume,
    };
    return () {
      final handle = slot.bus.play(source, volume: gain, looping: track.loop);
      return () {
        if (!_disposed && SoLoud.instance.getIsValidVoiceHandle(handle)) {
          unawaited(SoLoud.instance.stop(handle));
        }
      };
    };
  }

  static const int maxCachedSources = 44;

  // A minute of decoded stereo at 48 kHz costs ~22 MiB per cached source.
  static final _streamedAssets = {
    for (final sound in kTextBuiltinAmbSounds) sound.assetPath,
  };
  static const double _duckMultiplier = 0.46;

  // The sound board uses loadStructuredData for its waveform cache. Keep
  // playback independent of that cache's value type.
  late final _bundledLevels = rootBundle
      .loadString('assets/data/sound_peaks.json')
      .then((text) => jsonDecode(text) as Map<String, dynamic>);

  bool _initialized = false;
  bool _initFailed = false;
  Future<bool>? _initFuture;
  bool _disposed = false;

  double _bgmVolume = 0.65;
  double _ambVolume = 0.45;
  double _sfxVolume = 0.75;
  double _voiceVolume = 0.85;
  bool _muted = false;
  bool _voiceDucking = false;
  bool _suspended = false;

  _BusSlot? _bgmBus;
  _BusSlot? _previewBus;
  final Map<TextAudioFilter, _BusSlot> _ambBuses = {};
  final Map<TextAudioFilter, _BusSlot> _sfxBuses = {};
  final Map<TextAudioFilter, _BusSlot> _voiceBuses = {};

  final Map<String, AudioSource> _sourceCache = {};
  final Map<String, Future<AudioSource?>> _loadingSources = {};
  final List<AudioSource> _retiredSources = [];
  final Map<String, int> _fileEpoch = {};
  int _globalFileEpoch = 0;
  final Map<String, double> _normGainCache = {};
  final Map<String, Future<double>> _normGainPending = {};
  final Map<String, int> _normKeyEpoch = {};
  int _globalNormEpoch = 0;
  _ActiveBgmVoice? _activeBgm;
  int _bgmGen = 0;
  SoundHandle? _previewHandle;
  int _previewGen = 0;
  final Map<String, _ActiveAmbVoice> _activeAmb = {};
  final Map<String, int> _ambGen = {};
  final List<Timer> _pendingStopTimers = [];

  // On Windows a silent looping voice can outlive scheduleStop when a
  // bus is suspended. Retire only that particular source handle.
  void _endFade(SoundHandle handle, Duration delay) {
    final player = SoLoud.instance;
    player.scheduleStop(handle, delay);
    late final Timer cleanup;
    cleanup = Timer(delay + const Duration(milliseconds: 60), () {
      _pendingStopTimers.remove(cleanup);
      if (!_disposed &&
          player.isInitialized &&
          player.getIsValidVoiceHandle(handle)) {
        unawaited(player.stop(handle));
      }
    });
    _pendingStopTimers.add(cleanup);
  }

  Timer? _suspendPauseTimer;

  double get _effectiveBgmBusGain => (_muted || _suspended)
      ? 0.0
      : (_bgmVolume * (_voiceDucking ? _duckMultiplier : 1.0)).clamp(0.0, 1.0);

  double get _effectiveAmbBusGain => (_muted || _suspended)
      ? 0.0
      : (_ambVolume * (_voiceDucking ? _duckMultiplier : 1.0)).clamp(0.0, 1.0);

  double get _effectiveSfxBusGain =>
      (_muted || _suspended) ? 0.0 : _sfxVolume.clamp(0.0, 1.0);

  double get _effectiveVoiceBusGain =>
      (_muted || _suspended) ? 0.0 : _voiceVolume.clamp(0.0, 1.0);

  @override
  Future<bool> ensureInitialized() {
    if (_disposed || _initFailed) return Future.value(false);
    if (_initialized) return Future.value(true);
    return _initFuture ??= _doInit();
  }

  Future<bool> _doInit() async {
    try {
      final soloud = SoLoud.instance;
      if (!soloud.isInitialized) {
        await soloud.init();
      }
      // 主输出软压限，保障多轨开放叠加绝不削波破音
      try {
        soloud.filters.limiterFilter.activate();
        soloud.filters.limiterFilter.wet.value = 1.0;
        soloud.filters.limiterFilter.threshold.value = -6.0;
        soloud.filters.limiterFilter.outputCeiling.value = -1.0;
        soloud.filters.limiterFilter.kneeWidth.value = 10.0;
        soloud.filters.limiterFilter.attackTime.value = 2.0;
        soloud.filters.limiterFilter.releaseTime.value = 120.0;
      } catch (e) {
        AppLogger.w('SoLoud limiter activation skipped: $e', 'Soundscape');
      }

      final bgmBus = soloud.createMixingBus(name: 'bgm_main');
      _bgmBus = _BusSlot(
        bgmBus,
        bgmBus.playOnEngine(volume: _effectiveBgmBusGain),
      );
      final previewBus = soloud.createMixingBus(name: 'codex_preview');
      _previewBus = _BusSlot(
        previewBus,
        previewBus.playOnEngine(volume: _muted ? 0.0 : 1.0),
      );
      _buildFilterBusGroup('amb', _ambBuses, _effectiveAmbBusGain);
      _buildFilterBusGroup('sfx', _sfxBuses, _effectiveSfxBusGain);
      _buildFilterBusGroup('voice', _voiceBuses, _effectiveVoiceBusGain);

      _initialized = true;
      return true;
    } catch (e, s) {
      _initFailed = true;
      AppLogger.w(
        'SoLoud init unavailable, falling back to silent: $e',
        'Soundscape',
      );
      AppLogger.d('$s', 'Soundscape');
      return false;
    } finally {
      _initFuture = null;
    }
  }

  void _buildFilterBusGroup(
    String groupName,
    Map<TextAudioFilter, _BusSlot> target,
    double initialVolume,
  ) {
    final soloud = SoLoud.instance;
    for (final filter in TextAudioFilter.values) {
      final bus = soloud.createMixingBus(name: '${groupName}_${filter.name}');
      try {
        switch (filter) {
          case TextAudioFilter.none:
            break;
          case TextAudioFilter.muffled:
            bus.filters.biquadResonantFilter.activate();
          case TextAudioFilter.radio:
            bus.filters.biquadResonantFilter.activate();
            bus.filters.lofiFilter.activate();
          case TextAudioFilter.echo:
            bus.filters.echoFilter.activate();
        }
      } catch (e) {
        AppLogger.w(
          'SoLoud filter activate failed for $groupName/${filter.name}: $e',
          'Soundscape',
        );
      }
      final handle = bus.playOnEngine(volume: initialVolume);
      try {
        switch (filter) {
          case TextAudioFilter.none:
            break;
          case TextAudioFilter.muffled:
            bus.filters.biquadResonantFilter.type(soundHandle: handle).value =
                0.0; // LOWPASS
            bus.filters.biquadResonantFilter
                    .frequency(soundHandle: handle)
                    .value =
                420.0;
            bus.filters.biquadResonantFilter
                    .resonance(soundHandle: handle)
                    .value =
                1.15;
          case TextAudioFilter.radio:
            bus.filters.biquadResonantFilter.type(soundHandle: handle).value =
                2.0; // BANDPASS
            bus.filters.biquadResonantFilter
                    .frequency(soundHandle: handle)
                    .value =
                1650.0;
            bus.filters.biquadResonantFilter
                    .resonance(soundHandle: handle)
                    .value =
                2.1;
            bus.filters.lofiFilter.samplerate(soundHandle: handle).value =
                8200.0;
            bus.filters.lofiFilter.bitdepth(soundHandle: handle).value = 7.5;
            bus.filters.lofiFilter.wet(soundHandle: handle).value = 0.32;
          case TextAudioFilter.echo:
            bus.filters.echoFilter.wet(soundHandle: handle).value = 0.50;
            bus.filters.echoFilter.delay(soundHandle: handle).value = 0.21;
            bus.filters.echoFilter.decay(soundHandle: handle).value = 0.42;
            bus.filters.echoFilter.filter(soundHandle: handle).value = 0.35;
        }
      } catch (e) {
        AppLogger.w(
          'SoLoud filter param setup failed for $groupName/${filter.name}: $e',
          'Soundscape',
        );
      }
      target[filter] = _BusSlot(bus, handle);
    }
  }

  int _currentFileEpoch(String path, {required bool isFilePath}) =>
      isFilePath ? (_globalFileEpoch + (_fileEpoch[path] ?? 0)) : 0;

  void _drainRetiredSources() {
    if (!_initialized || _disposed || _retiredSources.isEmpty) return;
    final soloud = SoLoud.instance;
    _retiredSources.removeWhere((src) {
      if (src.handles.isNotEmpty) return false;
      unawaited(soloud.disposeSource(src).catchError((_) {}));
      return true;
    });
  }

  Future<AudioSource?> _loadSource(
    String path, {
    required bool isFilePath,
  }) async {
    _drainRetiredSources();
    final cacheKey = '${isFilePath ? "file" : "asset"}:$path';
    final loadEpoch = _currentFileEpoch(path, isFilePath: isFilePath);
    final cached = _sourceCache.remove(cacheKey);
    if (cached != null) {
      // Touch LRU order
      _sourceCache[cacheKey] = cached;
      return cached;
    }
    final inFlight = _loadingSources[cacheKey];
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        if (isFilePath && !await File(path).exists()) {
          return null;
        }
        final soloud = SoLoud.instance;
        final source = isFilePath
            ? await soloud.loadFile(path)
            : await soloud.loadAsset(
                path,
                mode: _streamedAssets.contains(path)
                    ? LoadMode.disk
                    : LoadMode.memory,
              );
        if (_disposed ||
            _currentFileEpoch(path, isFilePath: isFilePath) != loadEpoch) {
          try {
            await soloud.disposeSource(source);
          } catch (_) {}
          return null;
        }
        _sourceCache[cacheKey] = source;
        _evictUnusedSourcesIfNeeded();
        return source;
      } catch (e) {
        AppLogger.w('Failed to load audio source "$path": $e', 'Soundscape');
        return null;
      } finally {
        if (_currentFileEpoch(path, isFilePath: isFilePath) == loadEpoch) {
          _loadingSources.remove(cacheKey);
        }
      }
    }();
    _loadingSources[cacheKey] = future;
    return future;
  }

  void _evictUnusedSourcesIfNeeded() {
    _drainRetiredSources();
    if (_sourceCache.length <= maxCachedSources) return;
    final soloud = SoLoud.instance;
    final keys = _sourceCache.keys.toList();
    for (final key in keys) {
      if (_sourceCache.length <= maxCachedSources) break;
      final src = _sourceCache[key];
      if (src == null) continue;
      if (src.handles.isNotEmpty) continue;
      _sourceCache.remove(key);
      unawaited(soloud.disposeSource(src).catchError((_) {}));
    }
  }

  void _fadeGroup(
    Map<TextAudioFilter, _BusSlot> group,
    double targetVolume,
    Duration duration,
  ) {
    if (!_initialized || _disposed) return;
    final soloud = SoLoud.instance;
    for (final slot in group.values) {
      try {
        soloud.fadeVolume(slot.handle, targetVolume.clamp(0.0, 1.0), duration);
      } catch (_) {}
    }
  }

  void _fadeSingleSlot(_BusSlot? slot, double targetVolume, Duration duration) {
    if (!_initialized || _disposed || slot == null) return;
    try {
      SoLoud.instance.fadeVolume(
        slot.handle,
        targetVolume.clamp(0.0, 1.0),
        duration,
      );
    } catch (_) {}
  }

  @override
  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {
    if (!await ensureInitialized()) return;
    final soloud = SoLoud.instance;
    final fade = Duration(milliseconds: bgm.fadeMs.clamp(120, 8000));
    final targetVol = (bgm.vol * gainMultiplier).clamp(0.02, 2.2);
    final existing = _activeBgm;
    final srcEpoch = _currentFileEpoch(sourcePath, isFilePath: isFilePath);

    if (existing != null &&
        existing.id == bgm.id &&
        existing.sourcePath == sourcePath &&
        existing.sourceEpoch == srcEpoch) {
      existing.volume = targetVol;
      existing.gainMultiplier = gainMultiplier;
      try {
        soloud.fadeVolume(existing.handle, targetVol, fade);
      } catch (_) {}
      return;
    }

    final gen = ++_bgmGen;
    final source = await _loadSource(sourcePath, isFilePath: isFilePath);
    if (_disposed || _bgmGen != gen) return;
    if (source == null) return stopBgm(fadeMs: bgm.fadeMs);

    final slot = _bgmBus;
    if (slot == null) return;

    final prev = _activeBgm;
    if (prev != null) {
      _activeBgm = null;
      try {
        soloud.fadeVolume(prev.handle, 0.0, fade);
        _endFade(prev.handle, fade + const Duration(milliseconds: 50));
      } catch (_) {
        try {
          await soloud.stop(prev.handle);
        } catch (_) {}
      }
    }

    try {
      final handle = slot.bus.play(
        source,
        volume: 0.001,
        looping: bgm.loop,
        paused: _suspended,
      );
      if (!_suspended) {
        soloud.fadeVolume(handle, targetVol, fade);
      }
      _activeBgm = _ActiveBgmVoice(
        id: bgm.id,
        sourcePath: sourcePath,
        sourceEpoch: srcEpoch,
        handle: handle,
        volume: targetVol,
        gainMultiplier: gainMultiplier,
      );
    } catch (e) {
      AppLogger.w('Failed to start bgm "${bgm.id}": $e', 'Soundscape');
    }
  }

  @override
  Future<void> stopBgm({int fadeMs = 1000}) async {
    _bgmGen++;
    final voice = _activeBgm;
    _activeBgm = null;
    if (voice == null || !_initialized || _disposed) return;
    final soloud = SoLoud.instance;
    final fade = Duration(milliseconds: fadeMs.clamp(60, 6000));
    try {
      soloud.fadeVolume(voice.handle, 0.0, fade);
      _endFade(voice.handle, fade + const Duration(milliseconds: 50));
    } catch (_) {
      try {
        await soloud.stop(voice.handle);
      } catch (_) {}
    }
  }

  @override
  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {
    if (!await ensureInitialized()) return;
    final soloud = SoLoud.instance;
    final existing = _activeAmb[layer.id];
    final fade = Duration(milliseconds: layer.fadeMs.clamp(60, 6000));
    final targetVol = (layer.vol * gainMultiplier).clamp(0.02, 2.2);
    final srcEpoch = _currentFileEpoch(sourcePath, isFilePath: isFilePath);

    if (existing != null &&
        existing.sourcePath == sourcePath &&
        existing.sourceEpoch == srcEpoch &&
        existing.filter == layer.filter &&
        (existing.pan - layer.pan).abs() < 0.02 &&
        (existing.pitch - layer.pitch).abs() < 0.02) {
      existing.volume = targetVol;
      existing.gainMultiplier = gainMultiplier;
      try {
        soloud.fadeVolume(existing.handle, targetVol, fade);
      } catch (_) {}
      return;
    }
    if (existing != null) {
      await stopAmbLayer(layer.id, fadeMs: layer.fadeMs.clamp(120, 500));
    }

    final gen = (_ambGen[layer.id] ?? 0) + 1;
    _ambGen[layer.id] = gen;

    final source = await _loadSource(sourcePath, isFilePath: isFilePath);
    if (source == null || _disposed || _ambGen[layer.id] != gen) return;

    final slot = _ambBuses[layer.filter] ?? _ambBuses[TextAudioFilter.none];
    if (slot == null) return;

    try {
      final handle = slot.bus.play(
        source,
        volume: 0.001,
        pan: layer.pan,
        looping: true,
        paused: _suspended,
      );
      if ((layer.pitch - 1.0).abs() > 0.01) {
        soloud.setRelativePlaySpeed(handle, layer.pitch);
      }
      if (!_suspended) {
        soloud.fadeVolume(handle, targetVol, fade);
      }
      _activeAmb[layer.id] = _ActiveAmbVoice(
        id: layer.id,
        sourcePath: sourcePath,
        sourceEpoch: srcEpoch,
        handle: handle,
        filter: layer.filter,
        pan: layer.pan,
        pitch: layer.pitch,
        volume: targetVol,
        gainMultiplier: gainMultiplier,
        startedAt: DateTime.now(),
      );
    } catch (e) {
      AppLogger.w('Failed to start amb layer "${layer.id}": $e', 'Soundscape');
    }
  }

  @override
  Future<void> updateAmbLayerVolume(
    String id,
    double volume, {
    int fadeMs = 120,
  }) async {
    final voice = _activeAmb[id];
    if (voice == null || !_initialized || _disposed) return;
    voice.volume = (volume.clamp(0.0, 1.0) * voice.gainMultiplier).clamp(
      0.0,
      2.2,
    );
    try {
      SoLoud.instance.fadeVolume(
        voice.handle,
        voice.volume,
        Duration(milliseconds: fadeMs.clamp(30, 3000)),
      );
    } catch (_) {}
  }

  @override
  Future<void> stopAmbLayer(String id, {int fadeMs = 600}) async {
    _ambGen[id] = (_ambGen[id] ?? 0) + 1;
    final voice = _activeAmb.remove(id);
    if (voice == null || !_initialized || _disposed) return;
    final soloud = SoLoud.instance;
    final fade = Duration(milliseconds: fadeMs.clamp(50, 4000));
    try {
      soloud.fadeVolume(voice.handle, 0.0, fade);
      _endFade(voice.handle, fade + const Duration(milliseconds: 40));
    } catch (_) {
      try {
        await soloud.stop(voice.handle);
      } catch (_) {}
    }
  }

  @override
  Future<void> stopAllAmb({int fadeMs = 600}) async {
    final ids = _activeAmb.keys.toList();
    for (final k in _ambGen.keys.toList()) {
      _ambGen[k] = (_ambGen[k] ?? 0) + 1;
    }
    for (final id in ids) {
      await stopAmbLayer(id, fadeMs: fadeMs);
    }
  }

  @override
  Future<void> playSfx({
    required String sourcePath,
    required bool isFilePath,
    double volume = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {
    if (_muted || _suspended) return;
    if (!await ensureInitialized()) return;
    final source = await _loadSource(sourcePath, isFilePath: isFilePath);
    if (source == null || _disposed || _muted || _suspended) return;
    final slot = _sfxBuses[filter] ?? _sfxBuses[TextAudioFilter.none];
    if (slot == null) return;
    try {
      final handle = slot.bus.play(
        source,
        volume: volume.clamp(0.0, 2.0),
        pan: pan.clamp(-1.0, 1.0),
      );
      if ((pitch - 1.0).abs() > 0.01) {
        SoLoud.instance.setRelativePlaySpeed(handle, pitch.clamp(0.75, 1.30));
      }
    } catch (e) {
      AppLogger.w('Failed to play sfx "$sourcePath": $e', 'Soundscape');
    }
  }

  @override
  Future<void> playVoice({
    required String sourcePath,
    required bool isFilePath,
    double volume = 1.0,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {
    if (_muted || _suspended) return;
    if (!await ensureInitialized()) return;
    final source = await _loadSource(sourcePath, isFilePath: isFilePath);
    if (source == null || _disposed || _muted || _suspended) return;
    final slot = _voiceBuses[filter] ?? _voiceBuses[TextAudioFilter.none];
    if (slot == null) return;
    try {
      final handle = slot.bus.play(
        source,
        volume: volume.clamp(0.0, 2.0),
        pan: pan.clamp(-1.0, 1.0),
      );
      if ((pitch - 1.0).abs() > 0.01) {
        SoLoud.instance.setRelativePlaySpeed(handle, pitch.clamp(0.75, 1.30));
      }
    } catch (e) {
      AppLogger.w('Failed to play voice "$sourcePath": $e', 'Soundscape');
    }
  }

  @override
  void setBgmBusVolume(double volume) {
    _bgmVolume = volume.clamp(0.0, 1.0);
    _fadeSingleSlot(
      _bgmBus,
      _effectiveBgmBusGain,
      const Duration(milliseconds: 90),
    );
  }

  @override
  void setAmbBusVolume(double volume) {
    _ambVolume = volume.clamp(0.0, 1.0);
    _fadeGroup(
      _ambBuses,
      _effectiveAmbBusGain,
      const Duration(milliseconds: 90),
    );
  }

  @override
  void setSfxBusVolume(double volume) {
    _sfxVolume = volume.clamp(0.0, 1.0);
    _fadeGroup(
      _sfxBuses,
      _effectiveSfxBusGain,
      const Duration(milliseconds: 90),
    );
  }

  @override
  void setVoiceBusVolume(double volume) {
    _voiceVolume = volume.clamp(0.0, 1.0);
    _fadeGroup(
      _voiceBuses,
      _effectiveVoiceBusGain,
      const Duration(milliseconds: 90),
    );
  }

  @override
  void setMasterMuted(bool muted) {
    _muted = muted;
    const d = Duration(milliseconds: 80);
    _fadeSingleSlot(_bgmBus, _effectiveBgmBusGain, d);
    _fadeSingleSlot(_previewBus, _muted ? 0.0 : 1.0, d);
    _fadeGroup(_ambBuses, _effectiveAmbBusGain, d);
    _fadeGroup(_sfxBuses, _effectiveSfxBusGain, d);
    _fadeGroup(_voiceBuses, _effectiveVoiceBusGain, d);
  }

  @override
  Future<Duration?> playPreview({
    required String sourcePath,
    required bool isFilePath,
    required bool loop,
    double volume = 0.85,
  }) async {
    if (_muted) return null;
    if (!await ensureInitialized()) return null;
    await stopPreview(fadeMs: 80);
    final gen = ++_previewGen;
    final source = await _loadSource(sourcePath, isFilePath: isFilePath);
    if (source == null || _disposed || _muted || _previewGen != gen) {
      return null;
    }
    final slot = _previewBus;
    if (slot == null) return null;
    try {
      final handle = slot.bus.play(
        source,
        volume: volume.clamp(0.0, 2.0),
        looping: loop,
      );
      _previewHandle = handle;
      return SoLoud.instance.getLength(source);
    } catch (e) {
      AppLogger.w('Failed to play preview "$sourcePath": $e', 'Soundscape');
      return null;
    }
  }

  @override
  Future<void> stopPreview({int fadeMs = 180}) async {
    _previewGen++;
    final handle = _previewHandle;
    _previewHandle = null;
    if (handle == null || !_initialized || _disposed) return;
    final soloud = SoLoud.instance;
    final fade = Duration(milliseconds: fadeMs.clamp(30, 1200));
    try {
      soloud.fadeVolume(handle, 0.0, fade);
      _endFade(handle, fade + const Duration(milliseconds: 30));
    } catch (_) {
      try {
        await soloud.stop(handle);
      } catch (_) {}
    }
  }

  @override
  void evictCachedFile(String filePath) {
    if (filePath.trim().isEmpty) {
      _globalFileEpoch++;
      _globalNormEpoch++;
      _normGainCache.removeWhere((k, _) => k.startsWith('file:'));
      _normGainPending.removeWhere((k, _) => k.startsWith('file:'));
      _loadingSources.removeWhere((k, _) => k.startsWith('file:'));
      final fileKeys = _sourceCache.keys
          .where((k) => k.startsWith('file:'))
          .toList(growable: false);
      for (final k in fileKeys) {
        final src = _sourceCache.remove(k);
        if (src != null) {
          if (_initialized && !_disposed && src.handles.isEmpty) {
            unawaited(SoLoud.instance.disposeSource(src).catchError((_) {}));
          } else {
            _retiredSources.add(src);
          }
        }
      }
      _drainRetiredSources();
      return;
    }

    _fileEpoch[filePath] = (_fileEpoch[filePath] ?? 0) + 1;
    final key = 'file:$filePath';
    for (final suffix in const ['|amb', '|sfx']) {
      final normKey = '$key$suffix';
      _normKeyEpoch[normKey] = (_normKeyEpoch[normKey] ?? 0) + 1;
      _normGainCache.remove(normKey);
      _normGainPending.remove(normKey);
    }
    _loadingSources.remove(key);
    final src = _sourceCache.remove(key);
    if (src != null) {
      if (_initialized && !_disposed && src.handles.isEmpty) {
        unawaited(SoLoud.instance.disposeSource(src).catchError((_) {}));
      } else {
        _retiredSources.add(src);
      }
    }
    _drainRetiredSources();
  }

  @override
  Future<double> measureNormalizeGainDb({
    required String sourcePath,
    required bool isFilePath,
    required bool isAmb,
  }) async {
    final key =
        '${isFilePath ? "file" : "asset"}:$sourcePath|${isAmb ? "amb" : "sfx"}';
    final cached = _normGainCache[key];
    if (cached != null) return cached;
    final pending = _normGainPending[key];
    if (pending != null) return pending;

    final startEpoch = _globalNormEpoch + (_normKeyEpoch[key] ?? 0);
    final future = () async {
      try {
        if (!isFilePath) {
          // Use full-track measurements. Sparse RMS samples can mistake
          // transients for silence and boost them beyond the available headroom.
          final levels = await _bundledLevels;
          final row = levels[p.basename(sourcePath)] as Map<String, dynamic>?;
          if (row == null) return 0.0;
          final target = isAmb ? -23.0 : -20.0;
          final correction = target - (row['lufs'] as num).toDouble();
          final headroom = -1.5 - (row['truePeakDb'] as num).toDouble();
          return math.min(headroom, correction.clamp(-3.0, 1.5).toDouble());
        }
        final samples = await SoLoud.instance.readSamplesFromFile(
          sourcePath,
          4096,
          average: false,
        );
        if (samples.isEmpty) return 0.0;
        // 门控活跃采样：排除首尾静音拖尾对瞬发音效/渐入曲目 RMS 的拉低干扰
        var activeSumSq = 0.0;
        var activeCount = 0;
        var allSumSq = 0.0;
        for (var i = 0; i < samples.length; i++) {
          final v = samples[i].toDouble();
          if (!v.isFinite) continue;
          final sq = v * v;
          allSumSq += sq;
          if (v.abs() >= 0.002) {
            activeSumSq += sq;
            activeCount++;
          }
        }
        final rms = activeCount >= 32
            ? math.sqrt(activeSumSq / activeCount)
            : math.sqrt(allSumSq / samples.length);
        if (rms <= 1e-6) return 0.0;
        final dbfs = 20.0 * math.log(rms) / math.ln10;
        final targetDbfs = isAmb ? -18.0 : -15.0;
        final gainDb = (targetDbfs - dbfs).clamp(-12.0, 9.0).toDouble();
        if ((_globalNormEpoch + (_normKeyEpoch[key] ?? 0)) == startEpoch) {
          _normGainCache[key] = gainDb;
        }
        return gainDb;
      } catch (e) {
        AppLogger.d(
          'Auto-normalize measure skipped for "$sourcePath": $e',
          'Soundscape',
        );
        return 0.0;
      } finally {
        if ((_globalNormEpoch + (_normKeyEpoch[key] ?? 0)) == startEpoch) {
          _normGainPending.remove(key);
        }
      }
    }();
    _normGainPending[key] = future;
    return future;
  }

  @override
  void setVoiceDucking(bool active) {
    if (_voiceDucking == active) return;
    _voiceDucking = active;
    final d = Duration(milliseconds: active ? 200 : 600);
    _fadeSingleSlot(_bgmBus, _effectiveBgmBusGain, d);
    _fadeGroup(_ambBuses, _effectiveAmbBusGain, d);
  }

  @override
  void setSuspended(bool suspended) {
    if (_suspended == suspended) return;
    _suspended = suspended;
    _suspendPauseTimer?.cancel();
    _suspendPauseTimer = null;
    if (!_initialized || _disposed) return;
    final soloud = SoLoud.instance;
    if (suspended) {
      const fadeOut = Duration(milliseconds: 450);
      _fadeSingleSlot(_bgmBus, 0.0, fadeOut);
      _fadeGroup(_ambBuses, 0.0, fadeOut);
      _fadeGroup(_sfxBuses, 0.0, const Duration(milliseconds: 120));
      _fadeGroup(_voiceBuses, 0.0, const Duration(milliseconds: 180));
      _suspendPauseTimer = Timer(fadeOut, () {
        _suspendPauseTimer = null;
        if (!_suspended || !_initialized || _disposed) return;
        final bgm = _activeBgm;
        if (bgm != null) {
          try {
            soloud.setPause(bgm.handle, true);
          } catch (_) {}
        }
        for (final voice in _activeAmb.values) {
          try {
            soloud.setPause(voice.handle, true);
          } catch (_) {}
        }
      });
    } else {
      final bgm = _activeBgm;
      if (bgm != null) {
        try {
          soloud.setPause(bgm.handle, false);
          soloud.setVolume(bgm.handle, bgm.volume);
        } catch (_) {}
      }
      for (final voice in _activeAmb.values) {
        try {
          soloud.setPause(voice.handle, false);
          soloud.setVolume(voice.handle, voice.volume);
        } catch (_) {}
      }
      _fadeSingleSlot(
        _bgmBus,
        _effectiveBgmBusGain,
        const Duration(milliseconds: 780),
      );
      _fadeGroup(
        _ambBuses,
        _effectiveAmbBusGain,
        const Duration(milliseconds: 780),
      );
      _fadeGroup(
        _sfxBuses,
        _effectiveSfxBusGain,
        const Duration(milliseconds: 180),
      );
      _fadeGroup(
        _voiceBuses,
        _effectiveVoiceBusGain,
        const Duration(milliseconds: 180),
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _suspendPauseTimer?.cancel();
    _suspendPauseTimer = null;
    for (final t in _pendingStopTimers) {
      t.cancel();
    }
    _pendingStopTimers.clear();
    if (!_initialized) return;
    final soloud = SoLoud.instance;
    try {
      final bgm = _activeBgm;
      _activeBgm = null;
      if (bgm != null) {
        try {
          await soloud.stop(bgm.handle);
        } catch (_) {}
      }
      final prevH = _previewHandle;
      _previewHandle = null;
      if (prevH != null) {
        try {
          await soloud.stop(prevH);
        } catch (_) {}
      }
      for (final v in _activeAmb.values) {
        try {
          await soloud.stop(v.handle);
        } catch (_) {}
      }
      _activeAmb.clear();
      for (final src in _sourceCache.values) {
        try {
          await soloud.disposeSource(src);
        } catch (_) {}
      }
      _sourceCache.clear();
      for (final src in _retiredSources) {
        try {
          await soloud.disposeSource(src);
        } catch (_) {}
      }
      _retiredSources.clear();
      final bgmBus = _bgmBus;
      _bgmBus = null;
      if (bgmBus != null) {
        try {
          bgmBus.bus.dispose();
        } catch (_) {}
      }
      final previewBus = _previewBus;
      _previewBus = null;
      if (previewBus != null) {
        try {
          previewBus.bus.dispose();
        } catch (_) {}
      }
      for (final group in [_ambBuses, _sfxBuses, _voiceBuses]) {
        for (final slot in group.values) {
          try {
            slot.bus.dispose();
          } catch (_) {}
        }
        group.clear();
      }
      if (soloud.isInitialized) {
        await soloud.deinitAsync();
      }
    } catch (_) {}
  }
}

/// 沉浸声场会话控制器：管理开放多轨声场（软上限 6 轨）、单轮瞬发防抖护栏、
/// 故事自定义音频映射、回档/切故事快照同步与窗口最小化/切模式淡出暂停。
class TextSoundscapeController extends StateNotifier<TextSoundscapeLiveState> {
  TextSoundscapeController({
    required TextSoundscapeBackend backend,
    TextStudioStorageService? storage,
  }) : _backend = backend,
       _storage = storage,
       super(const TextSoundscapeLiveState());

  static const int maxConcurrentAmbLayers = 6;
  static const int maxAutoSfxPerTurn = 5;
  static const int sfxDebounceMs = 300;

  final TextSoundscapeBackend _backend;
  final TextStudioStorageService? _storage;

  String? _activeStoryId;
  List<TextCustomAudioEntry> _activeCustomEntries = const [];
  List<TextCustomAudioEntry> _baseAudioEntries = const [];
  Map<String, TextBaseSoundOverride> _builtinOverrides = const {};
  final _nextAlternate = <String>{};
  final Map<String, String> _storyAudioDirCache = {};

  final _previewAudioFiles = <String, Map<String, String>>{};
  void bindPreviewFiles(String id, Map<String, String>? files) {
    if (files == null) {
      _previewAudioFiles.remove(id);
    } else {
      _previewAudioFiles[id] = files;
    }
  }

  /// Rehearsals use the existing mixer without starting a second SoLoud engine.
  void bindPreviewAudio(String id, String? directory) {
    if (directory == null) {
      _storyAudioDirCache.remove(id);
    } else {
      _storyAudioDirCache[id] = directory;
    }
  }

  final Map<String, String> _worldAudioDirCache = {};
  String? _generalAudioDirCache;
  Timer? _previewAutoClearTimer;
  int _previewEpoch = 0;

  String? _activeTurnKey;
  int _turnAutoSfxCount = 0;
  DateTime? _lastAutoSfxAt;

  void applyPreferences({
    required bool muted,
    double? bgmVolume,
    required double ambVolume,
    required double sfxVolume,
    double? voiceVolume,
  }) {
    final bVol = (bgmVolume ?? state.bgmVolume).clamp(0.0, 1.0);
    final vVol = (voiceVolume ?? state.voiceVolume).clamp(0.0, 1.0);
    _backend.setMasterMuted(muted);
    _backend.setBgmBusVolume(bVol);
    _backend.setAmbBusVolume(ambVolume);
    _backend.setSfxBusVolume(sfxVolume);
    _backend.setVoiceBusVolume(vVol);
    state = state.copyWith(
      muted: muted,
      bgmVolume: bVol,
      ambVolume: ambVolume.clamp(0.0, 1.0),
      sfxVolume: sfxVolume.clamp(0.0, 1.0),
      voiceVolume: vVol,
    );
  }

  void setMuted(bool muted) {
    _backend.setMasterMuted(muted);
    state = state.copyWith(muted: muted);
  }

  void setBgmVolume(double volume) {
    final v = volume.clamp(0.0, 1.0);
    _backend.setBgmBusVolume(v);
    state = state.copyWith(bgmVolume: v);
  }

  void setAmbVolume(double volume) {
    final v = volume.clamp(0.0, 1.0);
    _backend.setAmbBusVolume(v);
    state = state.copyWith(ambVolume: v);
  }

  void setSfxVolume(double volume) {
    final v = volume.clamp(0.0, 1.0);
    _backend.setSfxBusVolume(v);
    state = state.copyWith(sfxVolume: v);
  }

  void setVoiceVolume(double volume) {
    final v = volume.clamp(0.0, 1.0);
    _backend.setVoiceBusVolume(v);
    state = state.copyWith(voiceVolume: v);
  }

  /// 预留给未来 TTS 播报开始/结束时调用，自动闪避持续声场。
  void setVoiceDucking(bool active) {
    if (!mounted || state.voiceDucking == active) return;
    _backend.setVoiceDucking(active);
    state = state.copyWith(voiceDucking: active);
  }

  void setSuspended(bool suspended) {
    if (!mounted || state.suspended == suspended) return;
    _backend.setSuspended(suspended);
    state = state.copyWith(suspended: suspended);
  }

  /// 同步全局「基础声库」自定义条目与内置 72 轨的用户覆写/增益/隐藏状态。
  void syncGlobalSoundLibrary(TextGeneralAssetPool pool) {
    _baseAudioEntries = List.unmodifiable(pool.baseAudioEntries);
    _builtinOverrides = Map.unmodifiable(pool.builtinSoundOverrides);
  }

  void evictCachedFile(String filePath) => _backend.evictCachedFile(filePath);

  void evictAllCachedFiles() => _backend.evictCachedFile('');

  Future<void> stopPreview({int fadeMs = 160}) async {
    _previewEpoch++;
    _previewAutoClearTimer?.cancel();
    _previewAutoClearTimer = null;
    if (mounted && state.previewingId != null) {
      state = state.copyWith(clearPreviewingId: true);
    }
    await _backend.stopPreview(fadeMs: fadeMs);
  }

  /// 切换故事或更新故事自定义音频列表时同步上下文（故事切换时按最新段落快照恢复声场与配乐）。
  Future<void> syncStoryContext({
    required String? storyId,
    required List<TextCustomAudioEntry> customEntries,
    List<TextSoundAmbLayer>? restoreLayers,
    TextSoundBgmState? restoreBgm,
    bool forceRestore = false,
  }) async {
    if (!mounted) return;
    final storyChanged = _activeStoryId != storyId;
    _activeStoryId = storyId;
    _activeCustomEntries = List.unmodifiable(customEntries);

    if (storyId != null &&
        customEntries.isNotEmpty &&
        _storage != null &&
        !_previewAudioFiles.containsKey(storyId) &&
        !_storyAudioDirCache.containsKey(storyId)) {
      try {
        final dir = await _storage.resolveStoryAudioDir(storyId);
        if (!mounted) return;
        _storyAudioDirCache[storyId] = dir.path;
      } catch (_) {}
    }

    if (!mounted) return;
    if (_activeStoryId != storyId) return;
    if (storyChanged || forceRestore) {
      if (restoreLayers == null || restoreLayers.isEmpty) {
        await stopAllAmb(fadeMs: 500);
      } else {
        await applyAmbSnapshot(restoreLayers, fadeMs: 750);
      }
      if (!mounted) return;
      if (_activeStoryId != storyId) return;
      await applyBgmSnapshot(restoreBgm, fadeMs: 900);
    }
  }

  /// 重置单轮自动 SFX 计数（每次新流式回合或用户点击「重演」时调用）。
  void beginTurnAudioGuard(String turnKey) {
    if (_activeTurnKey == turnKey) return;
    _activeTurnKey = turnKey;
    _turnAutoSfxCount = 0;
    _lastAutoSfxAt = null;
  }

  Future<String?> resolveAudioPath(String fileName, {String? storyId}) async {
    if (_storage == null) return null;
    final worldRef = TextWorldAssetRef.parseWorldRef(fileName);
    if (worldRef != null) {
      var dirPath = _worldAudioDirCache[worldRef.groupId];
      if (dirPath == null) {
        final dir = await _storage.resolveWorldAudioDir(worldRef.groupId);
        dirPath = dir.path;
        _worldAudioDirCache[worldRef.groupId] = dirPath;
      }
      return p.join(dirPath, worldRef.fileName);
    }
    final generalFile = TextWorldAssetRef.parseGeneralRef(fileName);
    if (generalFile != null) {
      var dirPath = _generalAudioDirCache;
      if (dirPath == null) {
        final dir = await _storage.resolveGeneralAudioDir();
        dirPath = dir.path;
        _generalAudioDirCache = dirPath;
      }
      return p.join(dirPath, generalFile);
    }
    final sid = storyId ?? _activeStoryId;
    if (sid == null) return null;
    final preview = _previewAudioFiles[sid];
    if (preview != null) return preview[fileName];
    var dirPath = _storyAudioDirCache[sid];
    if (dirPath == null) {
      final dir = await _storage.resolveStoryAudioDir(sid);
      dirPath = dir.path;
      _storyAudioDirCache[sid] = dirPath;
    }
    return p.join(dirPath, fileName);
  }

  Future<({String path, bool isFile, double gainMultiplier})?> _resolvePlayable(
    String resolvedId, {
    required bool isAmb,
    bool isBgm = false,
  }) async {
    Future<double> combineGain({
      required double userGainMultiplier,
      required bool autoNormalize,
      required String sourcePath,
      required bool isFilePath,
    }) async {
      if (!autoNormalize) return userGainMultiplier;
      final normDb = await _backend.measureNormalizeGainDb(
        sourcePath: sourcePath,
        isFilePath: isFilePath,
        isAmb: isAmb,
      );
      final normMult = math.pow(10.0, normDb / 20.0).toDouble();
      return (userGainMultiplier * normMult).clamp(0.08, 3.0).toDouble();
    }

    if (TextSoundscapeCatalog.isCustomId(resolvedId) || isBgm) {
      final slug = TextSoundscapeCatalog.isCustomId(resolvedId)
          ? resolvedId.substring(7)
          : resolvedId;
      TextCustomAudioEntry? match;
      for (final e in _activeCustomEntries) {
        if (e.id == slug || e.customRef == resolvedId) {
          match = e;
          break;
        }
      }
      if (match == null) {
        for (final e in _baseAudioEntries) {
          if (e.id == slug || e.customRef == resolvedId) {
            match = e;
            break;
          }
        }
      }
      if (match == null) return null;
      final filePath = await resolveAudioPath(match.fileName);
      if (filePath == null) return null;
      final gain = await combineGain(
        userGainMultiplier: match.gainMultiplier,
        autoNormalize: match.autoNormalize,
        sourcePath: filePath,
        isFilePath: true,
      );
      return (path: filePath, isFile: true, gainMultiplier: gain);
    }
    final spec = isAmb
        ? TextSoundscapeCatalog.findAmb(resolvedId)
        : TextSoundscapeCatalog.findSfx(resolvedId);
    if (spec == null) return null;
    final ov = _builtinOverrides[spec.id];
    if (ov != null && ov.hidden) return null;
    final userGain = ov?.gainMultiplier ?? 1.0;
    final autoNorm = ov?.autoNormalize ?? true;
    if (ov != null && ov.hasReplacedFile) {
      final rawFile = ov.customFileName!;
      final parsedGen = TextWorldAssetRef.parseGeneralRef(rawFile);
      if (parsedGen != null && _storage != null) {
        var dirPath = _generalAudioDirCache;
        if (dirPath == null) {
          final dir = await _storage.resolveGeneralAudioDir();
          dirPath = dir.path;
          _generalAudioDirCache = dirPath;
        }
        final fullPath = p.join(dirPath, parsedGen);
        final gain = await combineGain(
          userGainMultiplier: userGain,
          autoNormalize: autoNorm,
          sourcePath: fullPath,
          isFilePath: true,
        );
        return (path: fullPath, isFile: true, gainMultiplier: gain);
      }
    }
    // Select only after debouncing, resolving aliases and handling overrides.
    // Reserve this take before awaiting normalization so adjacent cues alternate.
    var path = spec.assetPath;
    final alternate = spec.alternatePath;
    if (alternate != null && !_nextAlternate.add(spec.id)) {
      _nextAlternate.remove(spec.id);
      path = alternate;
    }
    final gain = await combineGain(
      userGainMultiplier: userGain,
      autoNormalize: autoNorm,
      sourcePath: path,
      isFilePath: false,
    );
    return (path: path, isFile: false, gainMultiplier: gain);
  }

  /// 播放单轨互斥背景音乐（自动交叉淡入淡出，绝不打断环境音铺底）。
  Future<void> playBgm(
    String rawId, {
    double vol = 0.65,
    int fadeMs = 1200,
    bool loop = true,
    bool off = false,
  }) async {
    if (!mounted) return;
    final resolved = TextSoundscapeCatalog.resolveBgmId(rawId);
    if (resolved == null) return;
    if (resolved == 'off' || off) {
      await stopBgm(fadeMs: fadeMs);
      return;
    }
    final playable = await _resolvePlayable(
      resolved,
      isAmb: false,
      isBgm: true,
    );
    if (!mounted) return;
    if (playable == null) return stopBgm(fadeMs: fadeMs);

    final bgm = TextSoundBgmState(
      id: resolved,
      vol: vol.clamp(0.05, 1.0),
      fadeMs: fadeMs.clamp(120, 8000),
      loop: loop,
    );
    state = state.copyWith(activeBgm: bgm);
    await _backend.playBgm(
      bgm: bgm,
      sourcePath: playable.path,
      isFilePath: playable.isFile,
      gainMultiplier: playable.gainMultiplier,
    );
  }

  Future<void> stopBgm({int fadeMs = 1000}) async {
    if (!mounted) return;
    if (state.activeBgm != null) {
      state = state.copyWith(clearActiveBgm: true);
    }
    await _backend.stopBgm(fadeMs: fadeMs);
  }

  Future<void> applyBgmSnapshot(
    TextSoundBgmState? target, {
    int fadeMs = 1000,
  }) async {
    if (!mounted) return;
    if (target == null) {
      await stopBgm(fadeMs: fadeMs);
      return;
    }
    await playBgm(
      target.id,
      vol: target.vol,
      fadeMs: target.fadeMs != 1200 ? target.fadeMs : fadeMs,
      loop: target.loop,
    );
  }

  /// 设定集曲库独立试听任意自定义音频（走 `_previewBus`，不干扰故事声场，且故事暂停时仍可正常试听）。
  Future<void> auditionCustomEntry(
    TextCustomAudioEntry entry, {
    String? storyId,
  }) async {
    if (!mounted) return;
    final previewKey = entry.customRef;
    if (state.previewingId == previewKey) {
      await stopPreview();
      return;
    }
    final epoch = ++_previewEpoch;
    final filePath = await resolveAudioPath(entry.fileName, storyId: storyId);
    if (filePath == null || !mounted || _previewEpoch != epoch) return;

    final normDb = entry.autoNormalize
        ? await _backend.measureNormalizeGainDb(
            sourcePath: filePath,
            isFilePath: true,
            isAmb: entry.isAmb && !entry.isBgm && !entry.isSfx,
          )
        : 0.0;
    if (!mounted || _previewEpoch != epoch) return;
    final normMult = math.pow(10.0, normDb / 20.0).toDouble();
    final busVol = entry.isBgm
        ? state.bgmVolume
        : (entry.isSfx ? state.sfxVolume : state.ambVolume);
    final vol =
        (busVol * (entry.isSfx ? 0.90 : 0.72) * entry.gainMultiplier * normMult)
            .clamp(0.0, 2.0);
    await _preview(
      epoch,
      previewKey,
      filePath,
      isFile: true,
      loop: !entry.isSfx,
      volume: vol,
    );
  }

  /// 设定集「基础声库」独立试听内置 72 轨（实时应用用户替换文件与单轨增益微调）。
  Future<void> auditionBuiltinSound(String builtinId) async {
    if (!mounted) return;
    final spec =
        TextSoundscapeCatalog.findAmb(builtinId) ??
        TextSoundscapeCatalog.findSfx(builtinId);
    if (spec == null) return;
    if (state.previewingId == spec.id) {
      await stopPreview();
      return;
    }
    final epoch = ++_previewEpoch;
    final ov = _builtinOverrides[spec.id];
    String sourcePath = spec.assetPath;
    bool isFile = false;
    if (ov != null && ov.hasReplacedFile) {
      final parsedGen = TextWorldAssetRef.parseGeneralRef(ov.customFileName!);
      if (parsedGen != null && _storage != null) {
        var dirPath = _generalAudioDirCache;
        if (dirPath == null) {
          final dir = await _storage.resolveGeneralAudioDir();
          dirPath = dir.path;
          _generalAudioDirCache = dirPath;
        }
        if (!mounted || _previewEpoch != epoch) return;
        sourcePath = p.join(dirPath, parsedGen);
        isFile = true;
      }
    }
    final autoNorm = ov?.autoNormalize ?? true;
    final normDb = autoNorm
        ? await _backend.measureNormalizeGainDb(
            sourcePath: sourcePath,
            isFilePath: isFile,
            isAmb: spec.isAmbience,
          )
        : 0.0;
    if (!mounted || _previewEpoch != epoch) return;
    final normMult = math.pow(10.0, normDb / 20.0).toDouble();
    final busVol = spec.isAmbience ? state.ambVolume : state.sfxVolume;
    final gain = ov?.gainMultiplier ?? 1.0;
    final vol = (busVol * (spec.isAmbience ? 0.70 : 0.90) * gain * normMult)
        .clamp(0.0, 2.0);
    await _preview(
      epoch,
      spec.id,
      sourcePath,
      isFile: isFile,
      loop: spec.isAmbience,
      volume: vol,
    );
  }

  Future<void> _preview(
    int epoch,
    String id,
    String source, {
    required bool isFile,
    required bool loop,
    required double volume,
  }) async {
    _previewAutoClearTimer?.cancel();
    final length = await _backend.playPreview(
      sourcePath: source,
      isFilePath: isFile,
      loop: loop,
      volume: volume,
    );
    if (!mounted || epoch != _previewEpoch) return;
    if (length == null) {
      state = state.copyWith(clearPreviewingId: true);
      return;
    }
    state = state.copyWith(previewingId: id, previewDuration: length);
    if (!loop) {
      _previewAutoClearTimer = Timer(length, () {
        if (mounted && state.previewingId == id) {
          state = state.copyWith(clearPreviewingId: true);
        }
      });
    }
  }

  /// The inspector samples user tracks only when selected or auditioned.
  Future<List<int>> soundPeaks(String file, {String? storyId}) async {
    final path = await resolveAudioPath(file, storyId: storyId);
    if (path == null || !await File(path).exists()) return const [];
    final samples = await SoLoud.instance.readSamplesFromFile(
      path,
      128,
      average: true,
    );
    final peak = samples.fold<double>(0, (high, s) => math.max(high, s.abs()));
    if (peak == 0) return const [];
    return [
      for (final s in samples) (100 * math.pow(s.abs() / peak, .65)).round(),
    ];
  }

  Future<void> setAmbLayer(
    String rawId, {
    double vol = 0.60,
    int fadeMs = 900,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
    bool off = false,
  }) async {
    if (!mounted) return;
    final resolved = TextSoundscapeCatalog.resolveAmbId(rawId);
    if (resolved == null) return;
    if (resolved == 'off') {
      await stopAllAmb(fadeMs: fadeMs);
      return;
    }
    if (off) {
      await stopAmbLayer(resolved, fadeMs: fadeMs);
      return;
    }

    final playable = await _resolvePlayable(resolved, isAmb: true);
    if (playable == null || !mounted) return;

    final layer = TextSoundAmbLayer(
      id: resolved,
      vol: vol.clamp(0.05, 1.0),
      fadeMs: fadeMs.clamp(60, 6000),
      filter: filter,
      pan: pan.clamp(-1.0, 1.0),
      pitch: pitch.clamp(0.75, 1.30),
    );

    final next = [...state.activeLayers];
    final existingIdx = next.indexWhere((l) => l.id == resolved);
    if (existingIdx >= 0) {
      next[existingIdx] = layer;
    } else {
      // 温和软上限 6 轨：超限时平滑淡出最早一轨，保持开放多轨又不爆内存
      while (next.length >= maxConcurrentAmbLayers) {
        final oldest = next.removeAt(0);
        unawaited(_backend.stopAmbLayer(oldest.id, fadeMs: 800));
      }
      next.add(layer);
    }

    state = state.copyWith(activeLayers: List.unmodifiable(next));
    await _backend.setAmbLayer(
      layer: layer,
      sourcePath: playable.path,
      isFilePath: playable.isFile,
      gainMultiplier: playable.gainMultiplier,
    );
  }

  Future<void> setAmbLayerVolume(String id, double volume) async {
    if (!mounted) return;
    final v = volume.clamp(0.0, 1.0);
    final next = [
      for (final l in state.activeLayers) l.id == id ? l.copyWith(vol: v) : l,
    ];
    state = state.copyWith(activeLayers: List.unmodifiable(next));
    await _backend.updateAmbLayerVolume(id, v);
  }

  Future<void> stopAmbLayer(String id, {int fadeMs = 600}) async {
    if (!mounted) return;
    final next = state.activeLayers.where((l) => l.id != id).toList();
    if (next.length != state.activeLayers.length) {
      state = state.copyWith(activeLayers: List.unmodifiable(next));
    }
    await _backend.stopAmbLayer(id, fadeMs: fadeMs);
  }

  Future<void> stopAllAmb({int fadeMs = 600}) async {
    if (!mounted) return;
    if (state.activeLayers.isNotEmpty) {
      state = state.copyWith(activeLayers: const []);
    }
    await _backend.stopAllAmb(fadeMs: fadeMs);
  }

  /// 将活跃持续声场平滑同步到指定快照（用于回档、切分支、切故事或 `story_stage.amb_layers`）。
  Future<void> applyAmbSnapshot(
    List<TextSoundAmbLayer> target, {
    int fadeMs = 800,
  }) async {
    if (!mounted) return;
    final targetIds = target.map((e) => e.id).toSet();
    for (final existing in [...state.activeLayers]) {
      if (!mounted) return;
      if (!targetIds.contains(existing.id)) {
        await stopAmbLayer(existing.id, fadeMs: fadeMs);
      }
    }
    for (final layer in target) {
      if (!mounted) return;
      await setAmbLayer(
        layer.id,
        vol: layer.vol,
        fadeMs: layer.fadeMs != 900 ? layer.fadeMs : fadeMs,
        filter: layer.filter,
        pan: layer.pan,
        pitch: layer.pitch,
      );
    }
  }

  /// 播放瞬发音效；`fromAutoStream=true` 时启用单轮上限（5 次）与相邻防抖（300ms）。
  Future<void> playSfx(
    String rawId, {
    double vol = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
    bool fromAutoStream = false,
    String? turnKey,
  }) async {
    if (!mounted || state.muted || state.suspended) return;
    final resolved = TextSoundscapeCatalog.resolveSfxId(rawId);
    if (resolved == null) return;

    if (fromAutoStream) {
      if (turnKey != null && turnKey != _activeTurnKey) {
        beginTurnAudioGuard(turnKey);
      }
      if (_turnAutoSfxCount >= maxAutoSfxPerTurn) return;
      final now = DateTime.now();
      if (_lastAutoSfxAt != null &&
          now.difference(_lastAutoSfxAt!).inMilliseconds < sfxDebounceMs) {
        return;
      }
      _turnAutoSfxCount++;
      _lastAutoSfxAt = now;
    }

    final playable = await _resolvePlayable(resolved, isAmb: false);
    if (playable == null || !mounted) return;

    await _backend.playSfx(
      sourcePath: playable.path,
      isFilePath: playable.isFile,
      volume: (vol * playable.gainMultiplier).clamp(0.02, 2.0),
      filter: filter,
      pan: pan.clamp(-1.0, 1.0),
      pitch: pitch.clamp(0.75, 1.30),
    );
  }

  /// 预留给未来 TTS 语音总线的统一播报入口。
  Future<void> playVoiceFile(
    String filePath, {
    double vol = 1.0,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {
    if (!mounted || state.muted || state.suspended) return;
    await _backend.playVoice(
      sourcePath: filePath,
      isFilePath: true,
      volume: vol,
      filter: filter,
      pan: pan,
      pitch: pitch,
    );
  }

  @override
  void dispose() {
    _previewAutoClearTimer?.cancel();
    unawaited(_backend.dispose());
    super.dispose();
  }
}

final textSoundscapeBackendProvider = Provider<TextSoundscapeBackend>((ref) {
  final isTestEnv = Platform.environment.containsKey('FLUTTER_TEST');
  final backend = isTestEnv
      ? NoopTextSoundscapeBackend()
      : SoLoudTextSoundscapeBackend();
  final unregister = DesktopAppShutdownService.registerCleanup(
    backend.dispose,
    name: 'Text Soundscape SoLoud',
  );
  ref.onDispose(() {
    unregister();
    unawaited(backend.dispose());
  });
  return backend;
});

final textSoundscapeControllerProvider =
    StateNotifierProvider<TextSoundscapeController, TextSoundscapeLiveState>(
      (ref) => TextSoundscapeController(
        backend: ref.watch(textSoundscapeBackendProvider),
        storage: ref.read(textStudioStorageServiceProvider),
      ),
    );
