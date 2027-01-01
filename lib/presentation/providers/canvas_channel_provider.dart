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
        // v1 / v2 旧矢量主题平滑迁移到 v4（固定主题映射到最接近的新主题，池子开启全部主题）
        fixed = _migrateLegacyTheme(value['fixed']);
        pool = ChannelSettings.allThemes;
        final storedLevel = value['level'];
        level = storedLevel == ChannelLevel.soft.name
            ? ChannelLevel.soft
            : ChannelLevel.strong;
      } else if (ver == 3) {
        // v3 → v4 平滑升级：保留用户既有固定主题与已选 ASCII 主题，同时将实时世界自动纳入随机池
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
        fixed = _parseTheme(value['fixed']) ?? ChannelTheme.tidalAtrium;
        final parsedPool = <ChannelTheme>{};
        final retired = <String>{};
        final rawPool = value['pool'];
        if (rawPool is List) {
          for (final item in rawPool) {
            final parsed = _parseTheme(item);
            if (parsed != null) {
              parsedPool.add(parsed);
            } else if (item is String) {
              final name = item == 'sunken_megacity' ? 'sunkenMegacity' : item;
              if (_retiredThemes.contains(name)) retired.add(name);
            }
          }
        }
        // 旧版全选跟随新目录，自选池只在不足两个时补位。
        if (retired.isNotEmpty && parsedPool.length == 1) {
          parsedPool.add(
            parsedPool.contains(ChannelTheme.tidalAtrium)
                ? ChannelTheme.oneillColony
                : ChannelTheme.tidalAtrium,
          );
        } else if (retired.length == _retiredThemes.length &&
            ChannelSettings.allThemes.every(
              (t) =>
                  t == ChannelTheme.tidalAtrium ||
                  t == ChannelTheme.hangingCity ||
                  t == ChannelTheme.districtZero ||
                  t == ChannelTheme.whiteFoundry ||
                  t == ChannelTheme.tideBells ||
                  t == ChannelTheme.sleepingHarbor ||
                  t == ChannelTheme.eighthAfternoon ||
                  t == ChannelTheme.afterTheEbb ||
                  t == ChannelTheme.ringSea ||
                  t == ChannelTheme.northCoast ||
                  t == ChannelTheme.deepBlue ||
                  t == ChannelTheme.glassAge ||
                  t == ChannelTheme.seaWall ||
                  t == ChannelTheme.warmBed ||
                  parsedPool.contains(t),
            )) {
          parsedPool.addAll(ChannelSettings.allThemes);
        } else if (ver < _version &&
            ChannelSettings.allThemes.every(
              (t) =>
                  (ver < 17 && t == ChannelTheme.warmBed) ||
                  (ver < 16 && t == ChannelTheme.seaWall) ||
                  (ver < 15 && t == ChannelTheme.glassAge) ||
                  (ver < 14 && t == ChannelTheme.deepBlue) ||
                  (ver < 13 && t == ChannelTheme.northCoast) ||
                  (ver < 12 && t == ChannelTheme.ringSea) ||
                  (ver < 11 && t == ChannelTheme.afterTheEbb) ||
                  (ver < 10 && t == ChannelTheme.eighthAfternoon) ||
                  (ver < 9 && t == ChannelTheme.sleepingHarbor) ||
                  (ver < 8 && t == ChannelTheme.tideBells) ||
                  (ver < 7 && t == ChannelTheme.whiteFoundry) ||
                  (ver < 6 && t == ChannelTheme.districtZero) ||
                  parsedPool.contains(t),
            )) {
          // 只扩充旧版全选池，用户手动排除的主题保持不变。
          parsedPool.addAll(ChannelSettings.allThemes);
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

      // Activate random once on upgrade. Keep the saved mode from v5 onwards.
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
        highDefinition: value['highDefinition'] != false,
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
      'highDefinition': next.highDefinition,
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

const _retiredThemes = {
  'fogbound',
  'conservatory',
  'analog0333',
  'eldritchgaze',
  'moonmeadow',
  'sunkenMegacity',
};

const _randomDefaultVersion = 5;
const _version = 17;

ChannelTheme? _parseTheme(Object? raw) => switch (raw) {
  'level0' => ChannelTheme.level0,
  'leviathanWall' || 'leviathan_wall' => ChannelTheme.leviathanWall,
  'searail' => ChannelTheme.searail,
  'lanterndrift' => ChannelTheme.lanterndrift,
  'nuclearWinter' || 'nuclear_winter' => ChannelTheme.nuclearWinter,
  'subterraneanCistern' ||
  'subterranean_cistern' => ChannelTheme.subterraneanCistern,
  'brutalistDam' || 'brutalist_dam' => ChannelTheme.brutalistDam,
  'oneillColony' || 'oneill_colony' => ChannelTheme.oneillColony,
  'tidalAtrium' || 'tidal_atrium' => ChannelTheme.tidalAtrium,
  'hangingCity' || 'hanging_city' => ChannelTheme.hangingCity,
  'districtZero' || 'district_zero' => ChannelTheme.districtZero,
  'warmBed' || 'warm_bed' => ChannelTheme.warmBed,
  'seaWall' || 'sea_wall' => ChannelTheme.seaWall,
  'glassAge' || 'glass_age' => ChannelTheme.glassAge,
  'deepBlue' || 'deep_blue' => ChannelTheme.deepBlue,
  'northCoast' || 'north_coast' => ChannelTheme.northCoast,
  'ringSea' || 'ring_sea' => ChannelTheme.ringSea,
  'afterTheEbb' || 'after_the_ebb' => ChannelTheme.afterTheEbb,
  'eighthAfternoon' || 'eighth_afternoon' => ChannelTheme.eighthAfternoon,
  'sleepingHarbor' || 'sleeping_harbor' => ChannelTheme.sleepingHarbor,
  'tideBells' || 'tide_bells' => ChannelTheme.tideBells,
  'whiteFoundry' || 'white_foundry' => ChannelTheme.whiteFoundry,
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
  _ => ChannelTheme.tidalAtrium,
};

T _named<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((value) => value.name == name).firstOrNull ?? fallback;
