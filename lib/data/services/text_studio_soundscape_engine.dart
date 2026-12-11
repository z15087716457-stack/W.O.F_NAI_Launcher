import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path/path.dart' as p;

import '../../core/services/desktop_app_shutdown_service.dart';
import '../../core/utils/app_logger.dart';
import '../models/text_studio/text_soundscape_models.dart';
import 'text_studio_storage_service.dart';

/// 底层音频混音后端契约（生产环境走 SoLoud 四总线，测试环境自动走无声替身）。
abstract class TextSoundscapeBackend {
  Future<bool> ensureInitialized();

  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
  });

  Future<void> stopBgm({int fadeMs = 1000});

  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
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

  /// 切离文字工作区或最小化窗口时平滑淡出暂停，切回时平滑淡入恢复；普通失焦不触发。
  void setSuspended(bool suspended);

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
  }) async {}

  @override
  Future<void> stopBgm({int fadeMs = 1000}) async {}

  @override
  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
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
  Future<void> dispose() async {}
}

class _ActiveBgmVoice {
  _ActiveBgmVoice({
    required this.id,
    required this.sourcePath,
    required this.handle,
    required this.volume,
  });

  final String id;
  final String sourcePath;
  final SoundHandle handle;
  double volume;
}

class _ActiveAmbVoice {
  _ActiveAmbVoice({
    required this.id,
    required this.handle,
    required this.filter,
    required this.pan,
    required this.pitch,
    required this.volume,
    required this.startedAt,
  });

  final String id;
  final SoundHandle handle;
  final TextAudioFilter filter;
  final double pan;
  final double pitch;
  double volume;
  final DateTime startedAt;
}

class _BusSlot {
  _BusSlot(this.bus, this.handle);
  final Bus bus;
  final SoundHandle handle;
}

/// 基于 `flutter_soloud` 原生 C++ 引擎的三总线沉浸声场实现：
/// - 3 组逻辑总线：`amb`（持续声场）、`sfx`（瞬发音效）、预留 `voice`（未来 TTS 语音）；
/// - 每组逻辑总线预热 4 条 DSP 滤镜发送子总线（`none` / `muffled` / `radio` / `echo`），
///   多发同音源各自独立走不同滤镜互不干扰、零爆音；
/// - 全局主输出启用广播级 Soft Limiter，开放叠轨绝不削波；
/// - 温和软上限 6 轨持续声层（超限时平滑淡出最早一轨）。
class SoLoudTextSoundscapeBackend implements TextSoundscapeBackend {
  static const int maxCachedSources = 44;
  static const double _duckMultiplier = 0.46;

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
  final Map<TextAudioFilter, _BusSlot> _ambBuses = {};
  final Map<TextAudioFilter, _BusSlot> _sfxBuses = {};
  final Map<TextAudioFilter, _BusSlot> _voiceBuses = {};

  final Map<String, AudioSource> _sourceCache = {};
  final Map<String, Future<AudioSource?>> _loadingSources = {};
  _ActiveBgmVoice? _activeBgm;
  int _bgmGen = 0;
  final Map<String, _ActiveAmbVoice> _activeAmb = {};
  final Map<String, int> _ambGen = {};
  final List<Timer> _pendingStopTimers = [];

  double get _effectiveBgmBusGain =>
      (_muted || _suspended)
          ? 0.0
          : (_bgmVolume * (_voiceDucking ? _duckMultiplier : 1.0)).clamp(
              0.0,
              1.0,
            );

  double get _effectiveAmbBusGain =>
      (_muted || _suspended)
          ? 0.0
          : (_ambVolume * (_voiceDucking ? _duckMultiplier : 1.0)).clamp(
              0.0,
              1.0,
            );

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
      _buildFilterBusGroup('amb', _ambBuses, _effectiveAmbBusGain);
      _buildFilterBusGroup('sfx', _sfxBuses, _effectiveSfxBusGain);
      _buildFilterBusGroup('voice', _voiceBuses, _effectiveVoiceBusGain);

      _initialized = true;
      return true;
    } catch (e, s) {
      _initFailed = true;
      AppLogger.w('SoLoud init unavailable, falling back to silent: $e', 'Soundscape');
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
            bus.filters.biquadResonantFilter
                .type(soundHandle: handle)
                .value = 0.0; // LOWPASS
            bus.filters.biquadResonantFilter
                .frequency(soundHandle: handle)
                .value = 420.0;
            bus.filters.biquadResonantFilter
                .resonance(soundHandle: handle)
                .value = 1.15;
          case TextAudioFilter.radio:
            bus.filters.biquadResonantFilter
                .type(soundHandle: handle)
                .value = 2.0; // BANDPASS
            bus.filters.biquadResonantFilter
                .frequency(soundHandle: handle)
                .value = 1650.0;
            bus.filters.biquadResonantFilter
                .resonance(soundHandle: handle)
                .value = 2.1;
            bus.filters.lofiFilter
                .samplerate(soundHandle: handle)
                .value = 8200.0;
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

  Future<AudioSource?> _loadSource(String path, {required bool isFilePath}) async {
    final cacheKey = '${isFilePath ? "file" : "asset"}:$path';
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
            : await soloud.loadAsset(path);
        if (_disposed) {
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
        _loadingSources.remove(cacheKey);
      }
    }();
    _loadingSources[cacheKey] = future;
    return future;
  }

  void _evictUnusedSourcesIfNeeded() {
    if (_sourceCache.length <= maxCachedSources) return;
    final soloud = SoLoud.instance;
    final keys = _sourceCache.keys.toList();
    for (final key in keys) {
      if (_sourceCache.length <= maxCachedSources) break;
      final src = _sourceCache[key];
      if (src == null) continue;
      if (src.handles.isNotEmpty) continue;
      _sourceCache.remove(key);
      unawaited(
        soloud.disposeSource(src).catchError((_) {}),
      );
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
  }) async {
    if (!await ensureInitialized()) return;
    final soloud = SoLoud.instance;
    final fade = Duration(milliseconds: bgm.fadeMs.clamp(120, 8000));
    final existing = _activeBgm;

    if (existing != null &&
        existing.id == bgm.id &&
        existing.sourcePath == sourcePath) {
      existing.volume = bgm.vol;
      try {
        soloud.fadeVolume(existing.handle, bgm.vol, fade);
      } catch (_) {}
      return;
    }

    final gen = ++_bgmGen;
    final source = await _loadSource(sourcePath, isFilePath: isFilePath);
    if (source == null || _disposed || _bgmGen != gen) return;

    final slot = _bgmBus;
    if (slot == null) return;

    final prev = _activeBgm;
    if (prev != null) {
      _activeBgm = null;
      try {
        soloud.fadeVolume(prev.handle, 0.0, fade);
        soloud.scheduleStop(
          prev.handle,
          fade + const Duration(milliseconds: 50),
        );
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
        soloud.fadeVolume(handle, bgm.vol, fade);
      }
      _activeBgm = _ActiveBgmVoice(
        id: bgm.id,
        sourcePath: sourcePath,
        handle: handle,
        volume: bgm.vol,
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
      soloud.scheduleStop(voice.handle, fade + const Duration(milliseconds: 50));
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
  }) async {
    if (!await ensureInitialized()) return;
    final soloud = SoLoud.instance;
    final existing = _activeAmb[layer.id];
    final fade = Duration(milliseconds: layer.fadeMs.clamp(60, 6000));

    if (existing != null &&
        existing.filter == layer.filter &&
        (existing.pan - layer.pan).abs() < 0.02 &&
        (existing.pitch - layer.pitch).abs() < 0.02) {
      existing.volume = layer.vol;
      try {
        soloud.fadeVolume(existing.handle, layer.vol, fade);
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
        soloud.fadeVolume(handle, layer.vol, fade);
      }
      _activeAmb[layer.id] = _ActiveAmbVoice(
        id: layer.id,
        handle: handle,
        filter: layer.filter,
        pan: layer.pan,
        pitch: layer.pitch,
        volume: layer.vol,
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
    voice.volume = volume.clamp(0.0, 1.0);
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
      soloud.scheduleStop(voice.handle, fade + const Duration(milliseconds: 40));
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
        volume: volume.clamp(0.0, 1.0),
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
        volume: volume.clamp(0.0, 1.0),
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
    _fadeGroup(_ambBuses, _effectiveAmbBusGain, const Duration(milliseconds: 90));
  }

  @override
  void setSfxBusVolume(double volume) {
    _sfxVolume = volume.clamp(0.0, 1.0);
    _fadeGroup(_sfxBuses, _effectiveSfxBusGain, const Duration(milliseconds: 90));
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
    _fadeGroup(_ambBuses, _effectiveAmbBusGain, d);
    _fadeGroup(_sfxBuses, _effectiveSfxBusGain, d);
    _fadeGroup(_voiceBuses, _effectiveVoiceBusGain, d);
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
    if (!_initialized || _disposed) return;
    final soloud = SoLoud.instance;
    if (suspended) {
      const fadeOut = Duration(milliseconds: 450);
      _fadeSingleSlot(_bgmBus, 0.0, fadeOut);
      _fadeGroup(_ambBuses, 0.0, fadeOut);
      _fadeGroup(_sfxBuses, 0.0, const Duration(milliseconds: 120));
      _fadeGroup(_voiceBuses, 0.0, const Duration(milliseconds: 180));
      final bgm = _activeBgm;
      if (bgm != null) {
        try {
          soloud.schedulePause(bgm.handle, fadeOut);
        } catch (_) {}
      }
      for (final voice in _activeAmb.values) {
        try {
          soloud.schedulePause(voice.handle, fadeOut);
        } catch (_) {}
      }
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
      final bgmBus = _bgmBus;
      _bgmBus = null;
      if (bgmBus != null) {
        try {
          bgmBus.bus.dispose();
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
  final Map<String, String> _storyAudioDirCache = {};
  final Map<String, String> _worldAudioDirCache = {};
  String? _generalAudioDirCache;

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
        !_storyAudioDirCache.containsKey(storyId)) {
      try {
        final dir = await _storage.resolveStoryAudioDir(storyId);
        if (!mounted) return;
        _storyAudioDirCache[storyId] = dir.path;
      } catch (_) {}
    }

    if (!mounted) return;
    if (storyChanged || forceRestore) {
      if (restoreLayers == null || restoreLayers.isEmpty) {
        await stopAllAmb(fadeMs: 500);
      } else {
        await applyAmbSnapshot(restoreLayers, fadeMs: 750);
      }
      if (!mounted) return;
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

  Future<String?> _resolveCustomEntryFilePath(
    TextCustomAudioEntry entry, {
    String? storyId,
  }) async {
    if (_storage == null) return null;
    final worldRef = TextWorldAssetRef.parseWorldRef(entry.fileName);
    if (worldRef != null) {
      var dirPath = _worldAudioDirCache[worldRef.groupId];
      if (dirPath == null) {
        final dir = await _storage.resolveWorldAudioDir(worldRef.groupId);
        dirPath = dir.path;
        _worldAudioDirCache[worldRef.groupId] = dirPath;
      }
      return p.join(dirPath, worldRef.fileName);
    }
    final generalFile = TextWorldAssetRef.parseGeneralRef(entry.fileName);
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
    var dirPath = _storyAudioDirCache[sid];
    if (dirPath == null) {
      final dir = await _storage.resolveStoryAudioDir(sid);
      dirPath = dir.path;
      _storyAudioDirCache[sid] = dirPath;
    }
    return p.join(dirPath, entry.fileName);
  }

  Future<({String path, bool isFile})?> _resolvePlayable(
    String resolvedId, {
    required bool isAmb,
    bool isBgm = false,
  }) async {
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
      if (match == null) return null;
      final filePath = await _resolveCustomEntryFilePath(match);
      if (filePath == null) return null;
      return (path: filePath, isFile: true);
    }
    final spec = isAmb
        ? TextSoundscapeCatalog.findAmb(resolvedId)
        : TextSoundscapeCatalog.findSfx(resolvedId);
    if (spec == null) return null;
    return (path: spec.assetPath, isFile: false);
  }

  /// 播放单轨互斥背景音乐（自动交叉淡入淡出，绝不打断 AMB 持续声场）。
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
    if (playable == null || !mounted) return;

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

  /// 设定集曲库直接试听任意作用域（故事/世界观组/通用素材库）的自定义音频。
  Future<void> auditionCustomEntry(
    TextCustomAudioEntry entry, {
    String? storyId,
  }) async {
    if (!mounted) return;
    final filePath = await _resolveCustomEntryFilePath(
      entry,
      storyId: storyId,
    );
    if (filePath == null || !mounted) return;

    if (entry.isBgm) {
      if (state.activeBgm?.id == entry.customRef) {
        await stopBgm(fadeMs: 360);
        return;
      }
      final bgm = TextSoundBgmState(
        id: entry.customRef,
        vol: 0.70,
        fadeMs: 420,
      );
      state = state.copyWith(activeBgm: bgm);
      await _backend.playBgm(bgm: bgm, sourcePath: filePath, isFilePath: true);
      return;
    }

    if (entry.isSfx) {
      if (state.muted || state.suspended) return;
      await _backend.playSfx(
        sourcePath: filePath,
        isFilePath: true,
        volume: 0.85,
      );
      return;
    }

    // AMB / auto：若当前已在播则停止，否则直接开轨试听
    final isPlaying = state.activeLayers.any((l) => l.id == entry.customRef);
    if (isPlaying) {
      await stopAmbLayer(entry.customRef, fadeMs: 360);
      return;
    }
    final layer = TextSoundAmbLayer(
      id: entry.customRef,
      vol: 0.65,
      fadeMs: 420,
    );
    final next = [...state.activeLayers];
    while (next.length >= maxConcurrentAmbLayers) {
      final oldest = next.removeAt(0);
      unawaited(_backend.stopAmbLayer(oldest.id, fadeMs: 600));
    }
    next.add(layer);
    state = state.copyWith(activeLayers: List.unmodifiable(next));
    await _backend.setAmbLayer(
      layer: layer,
      sourcePath: filePath,
      isFilePath: true,
    );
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
    );
  }

  Future<void> setAmbLayerVolume(String id, double volume) async {
    if (!mounted) return;
    final v = volume.clamp(0.0, 1.0);
    final next = [
      for (final l in state.activeLayers)
        l.id == id ? l.copyWith(vol: v) : l,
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
      volume: vol.clamp(0.0, 1.0),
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
