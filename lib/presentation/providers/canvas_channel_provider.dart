import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';
import '../../core/utils/app_logger.dart';
import '../ui/channel/channel_contract.dart';
import '../ui/channel/channel_geometry.dart';

/// One seed per provider scope/process, independent of page mount/unmount.
final canvasChannelSeedProvider = Provider<int>(
  (ref) => Random().nextInt(1 << 31),
);

final canvasChannelNotifierProvider =
    NotifierProvider<CanvasChannelNotifier, ChannelSettings>(
      CanvasChannelNotifier.new,
    );

class CanvasChannelNotifier extends Notifier<ChannelSettings> {
  Future<void> _writes = Future.value();
  ChannelTheme? _lastPersistedRandomTheme;

  @override
  ChannelSettings build() {
    final baseSeed = ref.read(canvasChannelSeedProvider);
    try {
      final raw = ref
          .read(localStorageServiceProvider)
          .getSetting<Object>(StorageKeys.canvasChannelPreferences);
      final value = raw is String ? jsonDecode(raw) : raw;
      if (value is! Map) {
        _lastPersistedRandomTheme = null;
        return ChannelSettings(seed: baseSeed);
      }
      final storedVersion = value['version'];
      final ver = storedVersion is int ? storedVersion : 0;

      final ChannelTheme fixed;
      final Set<ChannelTheme> pool;
      final ChannelLevel level;

      if (ver < 3) {
        // v1 / v2 旧矢量主题平滑迁移到 v4（固定主题映射到最接近的新主题，池子开启全 19 景）
        fixed = _migrateLegacyTheme(value['fixed']);
        pool = ChannelSettings.allThemes;
        final storedLevel = value['level'];
        level = storedLevel == ChannelLevel.soft.name
            ? ChannelLevel.soft
            : ChannelLevel.strong;
      } else if (ver == 3) {
        // v3 → v4 平滑升级：保留用户既有固定主题与已选 ASCII 主题，同时将 14 景新实时世界自动纳入随机池
        fixed = _parseTheme(value['fixed']) ?? ChannelTheme.pelagic;
        final parsedAscii = <ChannelTheme>{};
        if (value['pool'] is List) {
          for (final item in value['pool'] as List) {
            final parsed = _parseTheme(item);
            if (parsed != null) parsedAscii.add(parsed);
          }
        }
        pool = Set.unmodifiable({
          ...ChannelSettings.shaderWorlds,
          ...(parsedAscii.length >= 2
              ? parsedAscii
              : ChannelSettings.asciiThemes),
        });
        level = _named(
          ChannelLevel.values,
          value['level'],
          ChannelLevel.strong,
        );
      } else {
        fixed = _parseTheme(value['fixed']) ?? ChannelTheme.sunkenMegacity;
        final parsedPool = <ChannelTheme>{};
        if (value['pool'] is List) {
          for (final item in value['pool'] as List) {
            final parsed = _parseTheme(item);
            if (parsed != null) parsedPool.add(parsed);
          }
        }
        pool = Set.unmodifiable(
          parsedPool.length >= 2 ? parsedPool : ChannelSettings.allThemes,
        );
        level = _named(
          ChannelLevel.values,
          value['level'],
          ChannelLevel.strong,
        );
      }

      final rawSide = value['sideTransparency'];
      final sideTransparency = rawSide is num && rawSide.isFinite
          ? (rawSide.toDouble().clamp(0.0, 1.0) * 100).round() / 100.0
          : ChannelSettings.defaultSideTransparency;

      // Activate random once on upgrade. Later choices use the v5 settings.
      final mode = ver < _randomDefaultVersion
          ? ChannelMode.random
          : _named(ChannelMode.values, value['mode'], ChannelMode.random);
      final lastRandom = _parseTheme(value['lastRandomTheme']);
      _lastPersistedRandomTheme = lastRandom;

      // 避开上次启动的主题。升级后首次抽取优先展示实时世界。
      final effectiveSeed = mode == ChannelMode.random
          ? ChannelEnv.seedAvoiding(
              pool,
              lastRandom,
              baseSeed,
              prefer: ver < _randomDefaultVersion && lastRandom == null
                  ? ChannelSettings.shaderWorlds
                  : null,
            )
          : baseSeed;

      return ChannelSettings(
        mode: mode,
        fixed: fixed,
        pool: pool,
        level: level,
        sideTransparency: sideTransparency,
        ruler: value['ruler'] is bool ? value['ruler'] as bool : true,
        motion: value['motion'] is bool ? value['motion'] as bool : true,
        altView: value['altView'] is bool ? value['altView'] as bool : false,
        seed: effectiveSeed,
      );
    } catch (error, stack) {
      AppLogger.e(
        'Failed to read canvas channel preferences',
        error,
        stack,
        'CanvasChannel',
      );
      _lastPersistedRandomTheme = null;
      return ChannelSettings(seed: baseSeed);
    }
  }

  /// 在生图页挂载后记录本次启动随机抽到的主题，保证下次重启自动避开连续重复。
  Future<void> rememberActiveRandomTheme() {
    final current = state;
    if (current.mode != ChannelMode.random) return Future.value();
    final active = ChannelEnv.of(current).activeTheme;
    if (_lastPersistedRandomTheme == active) return Future.value();
    return _persist(current, lastRandomTheme: active);
  }

  /// State changes synchronously; serial writes preserve the latest UI choice.
  /// The transient seed is deliberately absent from the stored payload.
  Future<void> set(ChannelSettings value) {
    final next = value.copyWith(
      pool: Set.unmodifiable(
        value.pool.length >= 2 ? value.pool : ChannelSettings.allThemes,
      ),
      sideTransparency:
          (value.sideTransparency.clamp(0.0, 1.0) * 100).round() / 100.0,
    );
    state = next;
    final lastRandom = next.mode == ChannelMode.random
        ? ChannelEnv.of(next).activeTheme
        : _lastPersistedRandomTheme;
    return _persist(next, lastRandomTheme: lastRandom);
  }

  Future<void> _persist(
    ChannelSettings next, {
    required ChannelTheme? lastRandomTheme,
  }) {
    _lastPersistedRandomTheme = lastRandomTheme;
    final payload = jsonEncode({
      'version': _version,
      'mode': next.mode.name,
      'fixed': next.fixed.name,
      'pool': [
        for (final theme in ChannelTheme.values)
          if (next.pool.contains(theme)) theme.name,
      ],
      'level': next.level.name,
      'sideTransparency': next.sideTransparency,
      'ruler': next.ruler,
      'motion': next.motion,
      'altView': next.altView,
      if (lastRandomTheme != null) 'lastRandomTheme': lastRandomTheme.name,
    });
    final storage = ref.read(localStorageServiceProvider);
    return _writes = _writes.then((_) async {
      try {
        await storage.setSetting(StorageKeys.canvasChannelPreferences, payload);
      } catch (error, stack) {
        AppLogger.e(
          'Failed to save canvas channel preferences',
          error,
          stack,
          'CanvasChannel',
        );
      }
    });
  }
}

const _randomDefaultVersion = 5;
const _version = _randomDefaultVersion;

ChannelTheme? _parseTheme(Object? raw) => switch (raw) {
  'level0' => ChannelTheme.level0,
  'fogbound' => ChannelTheme.fogbound,
  'conservatory' => ChannelTheme.conservatory,
  'analog0333' => ChannelTheme.analog0333,
  'eldritchgaze' => ChannelTheme.eldritchgaze,
  'leviathanWall' || 'leviathan_wall' => ChannelTheme.leviathanWall,
  'searail' => ChannelTheme.searail,
  'lanterndrift' => ChannelTheme.lanterndrift,
  'moonmeadow' => ChannelTheme.moonmeadow,
  'nuclearWinter' || 'nuclear_winter' => ChannelTheme.nuclearWinter,
  'subterraneanCistern' ||
  'subterranean_cistern' => ChannelTheme.subterraneanCistern,
  'brutalistDam' || 'brutalist_dam' => ChannelTheme.brutalistDam,
  'oneillColony' || 'oneill_colony' => ChannelTheme.oneillColony,
  'sunkenMegacity' || 'sunken_megacity' => ChannelTheme.sunkenMegacity,
  'pelagic' => ChannelTheme.pelagic,
  'nimbus' => ChannelTheme.nimbus,
  'cumulus' => ChannelTheme.cumulus,
  'aurora' || 'singularity' => ChannelTheme.aurora,
  'strata' => ChannelTheme.strata,
  _ => null,
};

ChannelTheme _migrateLegacyTheme(Object? raw) => switch (raw) {
  'pelagic' || 'abyss' || 'wave' => ChannelTheme.pelagic,
  'nimbus' || 'herb' || 'score' => ChannelTheme.nimbus,
  'cumulus' ||
  'circuit' ||
  'arcade' ||
  'caliber' ||
  'metro' => ChannelTheme.cumulus,
  'aurora' || 'singularity' || 'stars' || 'luna' => ChannelTheme.aurora,
  'strata' => ChannelTheme.strata,
  _ => ChannelTheme.sunkenMegacity,
};

T _named<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((value) => value.name == name).firstOrNull ?? fallback;
