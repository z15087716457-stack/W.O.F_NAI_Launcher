import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/presentation/providers/canvas_channel_provider.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_geometry.dart';

import '../../helpers/app_logger_test_isolation.dart';
import 'krita/agent_bridge_draft_test.dart' show MemoryDraftSettings;

class _SlowStorage extends MemoryDraftSettings {
  final gate = Completer<void>();
  var calls = 0;
  @override
  Future<void> setSetting<T>(String key, T value) async {
    calls++;
    if (calls == 1) await gate.future;
    if (calls == 2) throw StateError('synthetic write failure');
    await super.setSetting(key, value);
  }
}

ProviderContainer _container(LocalStorageService storage, int seed) =>
    ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        canvasChannelSeedProvider.overrideWithValue(seed),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  test('existing channels default to HD without changing the shot', () async {
    for (final old in [null, 'false', 0, true, false]) {
      final storage = MemoryDraftSettings();
      await storage.setSetting(
        StorageKeys.canvasChannelPreferences,
        jsonEncode({
          'version': 8,
          'mode': 'fixed',
          'fixed': 'lanterndrift',
          'altView': true,
          'motion': false,
          if (old != null) 'highDefinition': old,
        }),
      );
      final container = _container(storage, 2);
      final ch = container.read(canvasChannelNotifierProvider);
      expect(ch.fixed, ChannelTheme.lanterndrift);
      expect(ch.mode, ChannelMode.fixed);
      expect(ch.altView, isTrue);
      expect(ch.motion, isFalse);
      expect(ch.highDefinition, old != false);
      container.dispose();
    }
  });

  test(
    'real isolated storage survives restart; only the seed changes',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'canvas-channel-settings-',
      );
      Hive.init(dir.path);
      var box = await Hive.openBox(StorageKeys.settingsBox);
      await box.put('unrelated', 'preserved');
      final first = _container(LocalStorageService(), 17);
      expect(
        first.read(canvasChannelNotifierProvider),
        const ChannelSettings(seed: 17),
      );
      final value = first
          .read(canvasChannelNotifierProvider)
          .copyWith(
            mode: ChannelMode.fixed,
            fixed: ChannelTheme.tidalAtrium,
            pool: {
              ChannelTheme.tidalAtrium,
              ChannelTheme.oneillColony,
              ChannelTheme.hangingCity,
              ChannelTheme.districtZero,
            },
            level: ChannelLevel.standard,
            sideTransparency: 0.25,
            ruler: false,
            motion: false,
            highDefinition: false,
            altView: true,
            seed: 999,
          );
      await first.read(canvasChannelNotifierProvider.notifier).set(value);
      expect(first.read(canvasChannelNotifierProvider), value);
      final saved =
          jsonDecode(box.get(StorageKeys.canvasChannelPreferences) as String)
              as Map;
      expect(saved['version'], 17);
      expect(saved['sideTransparency'], 0.25);
      expect(saved['altView'], isTrue);
      expect(saved['highDefinition'], isFalse);
      expect(saved.containsKey('seed'), isFalse);
      expect(box.get('unrelated'), 'preserved');
      first.dispose();
      await box.close();
      box = await Hive.openBox(StorageKeys.settingsBox);
      final second = _container(LocalStorageService(), 23);
      expect(
        second.read(canvasChannelNotifierProvider),
        value.copyWith(seed: 23),
      );
      final sub = second.listen(canvasChannelNotifierProvider, (_, _) {});
      sub.close();
      await second.pump();
      expect(second.read(canvasChannelNotifierProvider).seed, 23);
      second.dispose();
      await Hive.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'launch-once random persists lastRandomTheme and avoids repeating next launch',
    () async {
      final storage = MemoryDraftSettings();
      const pool = {ChannelTheme.oneillColony, ChannelTheme.tidalAtrium};
      final first = _container(storage, 42);
      addTearDown(first.dispose);
      await first
          .read(canvasChannelNotifierProvider.notifier)
          .set(
            const ChannelSettings(
              mode: ChannelMode.random,
              pool: pool,
              seed: 42,
            ),
          );
      final firstActive = ChannelEnv.of(
        first.read(canvasChannelNotifierProvider),
      ).activeTheme;
      expect(pool, contains(firstActive));

      // Next launch with the exact same base seed must still pick the OTHER theme!
      final second = _container(storage, 42);
      addTearDown(second.dispose);
      final secondSettings = second.read(canvasChannelNotifierProvider);
      final secondActive = ChannelEnv.of(secondSettings).activeTheme;
      expect(pool, contains(secondActive));
      expect(secondActive, isNot(firstActive));

      // rememberActiveRandomTheme persists the new draw so the 3rd launch alternates again
      await second
          .read(canvasChannelNotifierProvider.notifier)
          .rememberActiveRandomTheme();
      final third = _container(storage, 42);
      addTearDown(third.dispose);
      final thirdActive = ChannelEnv.of(
        third.read(canvasChannelNotifierProvider),
      ).activeTheme;
      expect(thirdActive, firstActive);
    },
  );

  const retired = [
    'fogbound',
    'conservatory',
    'analog0333',
    'eldritchgaze',
    'moonmeadow',
    'sunkenMegacity',
  ];

  for (final name in [...retired, 'sunken_megacity']) {
    test(
      'retired $name falls back to the pool without losing user settings',
      () async {
        final storage = MemoryDraftSettings();
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 5,
          'mode': 'fixed',
          'fixed': name,
          'pool': [name, 'nuclearWinter'],
          'lastRandomTheme': name,
          'motion': false,
          'ruler': false,
          'sideTransparency': .29,
        });
        final container = _container(storage, 19);
        addTearDown(container.dispose);
        final restored = container.read(canvasChannelNotifierProvider);
        expect(
          restored,
          const ChannelSettings(
            mode: ChannelMode.fixed,
            fixed: ChannelTheme.tidalAtrium,
            pool: {ChannelTheme.nuclearWinter, ChannelTheme.tidalAtrium},
            seed: 19,
            motion: false,
            ruler: false,
            sideTransparency: .29,
          ),
        );
        await container
            .read(canvasChannelNotifierProvider.notifier)
            .set(restored);
        final saved =
            jsonDecode(
                  storage.values[StorageKeys.canvasChannelPreferences]
                      as String,
                )
                as Map;
        expect(saved['fixed'], 'tidalAtrium');
        expect(saved['pool'], ['nuclearWinter', 'tidalAtrium']);
        expect(saved.containsKey('lastRandomTheme'), isFalse);
      },
    );
  }

  test(
    'custom choices survive retirement and previous select-all follows the catalog',
    () {
      final old = ChannelTheme.values.where(
        (t) =>
            t != ChannelTheme.tidalAtrium &&
            t != ChannelTheme.hangingCity &&
            t != ChannelTheme.districtZero &&
            t != ChannelTheme.whiteFoundry &&
            t != ChannelTheme.tideBells &&
            t != ChannelTheme.sleepingHarbor &&
            t != ChannelTheme.eighthAfternoon &&
            t != ChannelTheme.afterTheEbb &&
            t != ChannelTheme.ringSea &&
            t != ChannelTheme.northCoast &&
            t != ChannelTheme.deepBlue &&
            t != ChannelTheme.glassAge &&
            t != ChannelTheme.seaWall &&
            t != ChannelTheme.warmBed,
      );
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 5,
          'mode': 'off',
          'fixed': 'oneill_colony',
          'pool': all
              ? [...old.map((t) => t.name), ...retired]
              : ['searail', 'fogbound', 'strata'],
        });
        final container = _container(storage, 14);
        addTearDown(container.dispose);
        final state = container.read(canvasChannelNotifierProvider);
        expect(state.mode, ChannelMode.off);
        expect(state.fixed, ChannelTheme.oneillColony);
        expect(
          state.pool,
          all
              ? ChannelSettings.allThemes
              : {ChannelTheme.searail, ChannelTheme.strata},
        );
      }
    },
  );

  test('only a previous select-all gains District Zero on upgrade', () async {
    final storage = MemoryDraftSettings();
    final previous = {...ChannelSettings.allThemes}
      ..remove(ChannelTheme.districtZero)
      ..remove(ChannelTheme.whiteFoundry)
      ..remove(ChannelTheme.tideBells)
      ..remove(ChannelTheme.sleepingHarbor)
      ..remove(ChannelTheme.eighthAfternoon)
      ..remove(ChannelTheme.afterTheEbb)
      ..remove(ChannelTheme.ringSea)
      ..remove(ChannelTheme.northCoast)
      ..remove(ChannelTheme.deepBlue)
      ..remove(ChannelTheme.glassAge)
      ..remove(ChannelTheme.seaWall)
      ..remove(ChannelTheme.warmBed);
    storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
      'version': 5,
      'mode': 'fixed',
      'fixed': 'hangingCity',
      'pool': previous.map((t) => t.name).toList(),
    });
    final initial = _container(storage, 12);
    addTearDown(initial.dispose);
    final restored = initial.read(canvasChannelNotifierProvider);
    expect(restored.mode, ChannelMode.fixed);
    expect(restored.fixed, ChannelTheme.hangingCity);
    expect(restored.pool, ChannelSettings.allThemes);

    // Restore a previous custom selection while using a newer fixed theme.
    await initial
        .read(canvasChannelNotifierProvider.notifier)
        .set(
          restored.copyWith(fixed: ChannelTheme.districtZero, pool: previous),
        );
    final restart = _container(storage, 13);
    addTearDown(restart.dispose);
    final saved = restart.read(canvasChannelNotifierProvider);
    expect(saved.pool, previous);
    expect(saved.fixed, ChannelTheme.districtZero);
  });

  test(
    'v16 select-all gains Warm Bed without changing exclusions or the chosen view',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.warmBed);
      expect(previous.length, 26);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final pool = {...previous};
        if (!all) pool.remove(ChannelTheme.northCoast);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 16,
          'mode': 'fixed',
          'fixed': 'sea_wall',
          'pool': pool.map((t) => t.name).toList(),
        });
        final first = _container(storage, 100);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.seaWall);
        expect(state.pool, all ? ChannelSettings.allThemes : pool);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                fixed: ChannelTheme.warmBed,
                altView: true,
                pool: pool,
              ),
            );
        final second = _container(storage, 101);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.warmBed);
        expect(saved.altView, isTrue);
        expect(saved.pool, pool);
      }
    },
  );

  test(
    'v15 select-all gains Below Sea Level without changing exclusions or the chosen view',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(previous.length, 25);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final pool = {...previous};
        if (!all) pool.remove(ChannelTheme.northCoast);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 15,
          'mode': 'fixed',
          'fixed': 'glass_age',
          'pool': pool.map((t) => t.name).toList(),
        });
        final first = _container(storage, 100);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.glassAge);
        expect(state.pool, all ? ChannelSettings.allThemes : pool);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                fixed: ChannelTheme.seaWall,
                altView: true,
                pool: pool,
              ),
            );
        final second = _container(storage, 101);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.seaWall);
        expect(saved.altView, isTrue);
        expect(saved.pool, pool);
      }
    },
  );

  test(
    'v14 select-all gains Glass Age, custom pools and bedroom selection persist',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(previous.length, 24);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final pool = {...previous};
        if (!all) pool.remove(ChannelTheme.northCoast);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 14,
          'mode': 'fixed',
          'fixed': 'deep_blue',
          'pool': pool.map((t) => t.name).toList(),
        });
        final first = _container(storage, 100);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.deepBlue);
        expect(state.pool, all ? ChannelSettings.allThemes : pool);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                fixed: ChannelTheme.glassAge,
                altView: true,
                pool: pool,
              ),
            );
        final second = _container(storage, 101);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.glassAge);
        expect(saved.altView, isTrue);
        expect(saved.pool, pool);
      }
    },
  );

  test(
    'v13 select-all gains Deep Blue, custom pools and v14 exclusions persist',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(previous.length, 23);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final pool = {...previous};
        if (!all) pool.remove(ChannelTheme.northCoast);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 13,
          'mode': 'fixed',
          'fixed': 'north_coast',
          'pool': pool.map((t) => t.name).toList(),
        });
        final first = _container(storage, 98);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.northCoast);
        expect(state.pool, all ? ChannelSettings.allThemes : pool);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(state.copyWith(fixed: ChannelTheme.deepBlue, pool: pool));
        final second = _container(storage, 99);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.deepBlue);
        expect(saved.pool, pool);
      }
    },
  );

  test(
    'v12 select-all adds North Coast without restoring deselected themes',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(previous.length, 22);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final pool = {...previous};
        if (!all) pool.remove(ChannelTheme.ringSea);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 12,
          'mode': 'fixed',
          'fixed': 'ring_sea',
          'pool': pool.map((t) => t.name).toList(),
        });
        final first = _container(storage, 93);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.ringSea);
        expect(state.pool, all ? ChannelSettings.allThemes : pool);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(state.copyWith(fixed: ChannelTheme.northCoast, pool: pool));
        final second = _container(storage, 94);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.northCoast);
        expect(saved.pool, pool);
      }
    },
  );

  test(
    'v11 select-all gains Ring Sea but custom pools and current exclusions persist',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.ringSea)
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(previous.length, 21);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final pool = {...previous};
        if (!all) pool.remove(ChannelTheme.afterTheEbb);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 11,
          'mode': 'fixed',
          'fixed': 'searail',
          'pool': pool.map((t) => t.name).toList(),
        });
        final first = _container(storage, 91);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.searail);
        expect(state.pool, all ? ChannelSettings.allThemes : pool);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(state.copyWith(fixed: ChannelTheme.ringSea, pool: pool));
        final second = _container(storage, 92);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.ringSea);
        expect(saved.pool, pool);
      }
    },
  );

  test(
    'v10 select-all gains After the Ebb, the current version saves the view and exclusions',
    () async {
      final old = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.afterTheEbb)
        ..remove(ChannelTheme.ringSea)
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(old.length, 20);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final previous = {...old};
        if (!all) previous.remove(ChannelTheme.eighthAfternoon);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 10,
          'mode': 'fixed',
          'fixed': 'eighthAfternoon',
          'pool': previous.map((t) => t.name).toList(),
        });
        final first = _container(storage, 71);
        addTearDown(first.dispose);
        final restored = first.read(canvasChannelNotifierProvider);
        expect(restored.fixed, ChannelTheme.eighthAfternoon);
        expect(restored.pool, all ? ChannelSettings.allThemes : previous);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              restored.copyWith(
                fixed: ChannelTheme.afterTheEbb,
                altView: true,
                pool: previous,
              ),
            );
        final second = _container(storage, 72);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.afterTheEbb);
        expect(saved.altView, isTrue);
        expect(saved.pool, previous);
      }
    },
  );

  test(
    'v9 full pools gain the meadow, and custom exclusions survive restart',
    () async {
      final old = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.eighthAfternoon)
        ..remove(ChannelTheme.afterTheEbb)
        ..remove(ChannelTheme.ringSea)
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(old.length, 19);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final previous = {...old};
        if (!all) previous.remove(ChannelTheme.sleepingHarbor);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 9,
          'mode': 'fixed',
          'fixed': 'sleepingHarbor',
          'pool': previous.map((t) => t.name).toList(),
        });
        final first = _container(storage, 23);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.sleepingHarbor);
        expect(state.pool, all ? ChannelSettings.allThemes : previous);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                fixed: ChannelTheme.eighthAfternoon,
                altView: true,
                pool: previous,
              ),
            );
        final second = _container(storage, 24);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.pool, previous);
        expect(saved.fixed, ChannelTheme.eighthAfternoon);
        expect(saved.altView, isTrue);
      }
    },
  );

  test(
    'v8 follows the catalog only for select-all, v9 respects exclusions',
    () async {
      final old = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.sleepingHarbor)
        ..remove(ChannelTheme.eighthAfternoon)
        ..remove(ChannelTheme.afterTheEbb)
        ..remove(ChannelTheme.ringSea)
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(old.length, 18);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final previous = {...old};
        if (!all) previous.remove(ChannelTheme.tideBells);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 8,
          'mode': 'fixed',
          'fixed': 'tideBells',
          'pool': previous.map((t) => t.name).toList(),
        });
        final first = _container(storage, 15);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, ChannelTheme.tideBells);
        expect(state.pool, all ? ChannelSettings.allThemes : previous);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                fixed: ChannelTheme.sleepingHarbor,
                altView: true,
                pool: previous,
              ),
            );
        final second = _container(storage, 16);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.pool, previous);
        expect(saved.fixed, ChannelTheme.sleepingHarbor);
        expect(saved.altView, isTrue);
      }
    },
  );

  test(
    'v7 adds Tide Bells only for select-all and keeps an explicit v8 exclusion',
    () async {
      final v7 = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.tideBells)
        ..remove(ChannelTheme.sleepingHarbor)
        ..remove(ChannelTheme.eighthAfternoon)
        ..remove(ChannelTheme.afterTheEbb)
        ..remove(ChannelTheme.ringSea)
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      expect(v7.length, 17);
      for (final all in [true, false]) {
        final storage = MemoryDraftSettings();
        final previous = {...v7};
        if (!all) previous.remove(ChannelTheme.whiteFoundry);
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 7,
          'mode': 'random',
          'pool': previous.map((t) => t.name).toList(),
          'lastRandomTheme': 'searail',
        });
        final first = _container(storage, 15);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.pool, all ? ChannelSettings.allThemes : previous);
        expect(ChannelEnv.of(state).activeTheme, isNot(ChannelTheme.searail));
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                mode: ChannelMode.fixed,
                fixed: ChannelTheme.tideBells,
                pool: previous,
                altView: true,
                motion: false,
              ),
            );
        final second = _container(storage, 16);
        addTearDown(second.dispose);
        final saved = second.read(canvasChannelNotifierProvider);
        expect(saved.fixed, ChannelTheme.tideBells);
        expect(saved.mode, ChannelMode.fixed);
        expect(saved.pool, previous);
        expect(saved.altView, isTrue);
        expect(saved.motion, isFalse);
      }
    },
  );

  test(
    'v6 select-all gains White Foundry and explicit exclusions survive',
    () async {
      final previous = {...ChannelSettings.allThemes}
        ..remove(ChannelTheme.whiteFoundry)
        ..remove(ChannelTheme.tideBells)
        ..remove(ChannelTheme.sleepingHarbor)
        ..remove(ChannelTheme.eighthAfternoon)
        ..remove(ChannelTheme.afterTheEbb)
        ..remove(ChannelTheme.ringSea)
        ..remove(ChannelTheme.northCoast)
        ..remove(ChannelTheme.deepBlue)
        ..remove(ChannelTheme.glassAge)
        ..remove(ChannelTheme.seaWall)
        ..remove(ChannelTheme.warmBed);
      for (final all in [true, false]) {
        final choice = {...previous};
        if (!all) choice.remove(ChannelTheme.districtZero);
        final storage = MemoryDraftSettings();
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 6,
          'mode': 'fixed',
          'fixed': 'oneillColony',
          'pool': choice.map((t) => t.name).toList(),
        });
        final initial = _container(storage, 12);
        addTearDown(initial.dispose);
        final state = initial.read(canvasChannelNotifierProvider);
        expect(state.pool, all ? ChannelSettings.allThemes : choice);

        await initial
            .read(canvasChannelNotifierProvider.notifier)
            .set(
              state.copyWith(
                fixed: ChannelTheme.whiteFoundry,
                pool: previous,
                altView: true,
                motion: false,
              ),
            );
        final restart = _container(storage, 13);
        addTearDown(restart.dispose);
        final saved = restart.read(canvasChannelNotifierProvider);
        expect(saved.pool, previous);
        expect(saved.fixed, ChannelTheme.whiteFoundry);
        expect(saved.altView, isTrue);
        expect(saved.motion, isFalse);
      }
    },
  );

  for (final theme in [
    ChannelTheme.lanterndrift,
    ChannelTheme.nuclearWinter,
    ChannelTheme.level0,
    ChannelTheme.brutalistDam,
  ]) {
    test(
      '${theme.name} keeps the legacy selection and persists the second view',
      () async {
        final storage = MemoryDraftSettings();
        storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
          'version': 7,
          'mode': 'fixed',
          'fixed': theme.name,
          'pool': [theme.name, 'searail'],
        });
        final first = _container(storage, 7);
        addTearDown(first.dispose);
        final state = first.read(canvasChannelNotifierProvider);
        expect(state.fixed, theme);
        expect(state.altView, isFalse);
        await first
            .read(canvasChannelNotifierProvider.notifier)
            .set(state.copyWith(altView: true));
        final restart = _container(storage, 17);
        addTearDown(restart.dispose);
        final saved = restart.read(canvasChannelNotifierProvider);
        expect(saved.fixed, theme);
        expect(saved.altView, isTrue);
        expect(saved.pool, {theme, ChannelTheme.searail});
      },
    );
  }

  test('hanging city is restored without changing a custom pool', () {
    final storage = MemoryDraftSettings();
    storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
      'version': 5,
      'mode': 'fixed',
      'fixed': 'hanging_city',
      'pool': ['hangingCity', 'tidalAtrium'],
    });
    final container = _container(storage, 3);
    addTearDown(container.dispose);
    final state = container.read(canvasChannelNotifierProvider);
    expect(state.fixed, ChannelTheme.hangingCity);
    expect(state.pool, {ChannelTheme.hangingCity, ChannelTheme.tidalAtrium});
  });

  for (final raw in <Object?>[
    null,
    'broken-json',
    '[]',
    jsonEncode({
      'version': 5,
      'mode': 'future',
      'fixed': 9,
      'pool': ['pelagic', 'pelagic', 'removed'],
      'level': false,
      'sideTransparency': 'opaque',
      'ruler': 3,
      'motion': 'false',
      'altView': 'yes',
      'seed': 99,
    }),
  ]) {
    test('invalid preference fields recover defaults: $raw', () {
      final storage = MemoryDraftSettings();
      storage.values[StorageKeys.canvasChannelPreferences] = raw;
      final container = _container(storage, 31);
      addTearDown(container.dispose);
      expect(
        container.read(canvasChannelNotifierProvider),
        const ChannelSettings(seed: 31),
      );
    });
  }

  test('legacy themes migrate and random mode includes the new worlds', () {
    final storage = MemoryDraftSettings();
    storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
      'version': 1,
      'mode': 'fixed',
      'fixed': 'stars',
      'pool': ['stars', 'wave'],
      'level': 'standard',
      'ruler': false,
      'motion': false,
    });
    final v1 = _container(storage, 5);
    addTearDown(v1.dispose);
    final migratedV1 = v1.read(canvasChannelNotifierProvider);
    expect(ChannelEnv.of(migratedV1).activeTheme.isShaderWorld, isTrue);
    expect(
      migratedV1.copyWith(seed: 5),
      const ChannelSettings(
        mode: ChannelMode.random,
        fixed: ChannelTheme.aurora,
        pool: ChannelSettings.allThemes,
        level: ChannelLevel.strong,
        ruler: false,
        motion: false,
        seed: 5,
      ),
    );

    storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
      'version': 2,
      'mode': 'off',
      'fixed': 'circuit',
      'pool': ['stars', 'luna'],
      'level': 'soft',
    });
    final v2 = _container(storage, 8);
    addTearDown(v2.dispose);
    final migratedV2 = v2.read(canvasChannelNotifierProvider);
    expect(ChannelEnv.of(migratedV2).activeTheme.isShaderWorld, isTrue);
    expect(
      migratedV2.copyWith(seed: 8),
      const ChannelSettings(
        mode: ChannelMode.random,
        fixed: ChannelTheme.cumulus,
        pool: ChannelSettings.allThemes,
        level: ChannelLevel.soft,
        seed: 8,
      ),
    );

    // v3 → v4 keeps user's fixed & selected ASCII themes, adds all GPU worlds to pool,
    // and prefers drawing a brand-new GPU world on the first v4 upgrade launch!
    storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
      'version': 3,
      'mode': 'random',
      'fixed': 'singularity',
      'pool': ['pelagic', 'singularity', 'strata'],
      'level': 'standard',
    });
    final v3 = _container(storage, 9);
    addTearDown(v3.dispose);
    final migrated = v3.read(canvasChannelNotifierProvider);
    expect(migrated.mode, ChannelMode.random);
    expect(migrated.fixed, ChannelTheme.aurora);
    expect(migrated.level, ChannelLevel.standard);
    expect(migrated.pool, {
      ...ChannelSettings.shaderWorlds,
      ChannelTheme.pelagic,
      ChannelTheme.aurora,
      ChannelTheme.strata,
    });
    expect(ChannelEnv.of(migrated).activeTheme.isShaderWorld, isTrue);
  });

  test('new installations start in random mode', () {
    final container = _container(MemoryDraftSettings(), 12);
    addTearDown(container.dispose);
    final settings = container.read(canvasChannelNotifierProvider);
    expect(settings.mode, ChannelMode.random);
    expect(settings.pool, ChannelSettings.allThemes);
  });

  for (final previousMode in [ChannelMode.fixed, ChannelMode.off]) {
    test('upgrades from ${previousMode.name} to random once', () async {
      final storage = MemoryDraftSettings();
      const pool = {ChannelTheme.oneillColony, ChannelTheme.pelagic};
      storage.values[StorageKeys.canvasChannelPreferences] = jsonEncode({
        'version': 4,
        'mode': previousMode.name,
        'fixed': 'pelagic',
        'pool': pool.map((theme) => theme.name).toList(),
        'motion': false,
      });
      final container = _container(storage, 12);
      addTearDown(container.dispose);
      final notifier = container.read(canvasChannelNotifierProvider.notifier);
      final settings = container.read(canvasChannelNotifierProvider);
      expect(settings.mode, ChannelMode.random);
      expect(settings.fixed, ChannelTheme.pelagic);
      expect(settings.pool, pool);
      expect(settings.motion, isFalse);
      expect(ChannelEnv.of(settings).activeTheme, ChannelTheme.oneillColony);
      await notifier.rememberActiveRandomTheme();

      final restarted = _container(storage, 12);
      addTearDown(restarted.dispose);
      final afterRestart = restarted.read(canvasChannelNotifierProvider);
      expect(afterRestart.mode, ChannelMode.random);
      expect(ChannelEnv.of(afterRestart).activeTheme, ChannelTheme.pelagic);
      await restarted
          .read(canvasChannelNotifierProvider.notifier)
          .set(afterRestart.copyWith(mode: previousMode));

      final afterUserChoice = _container(storage, 12);
      addTearDown(afterUserChoice.dispose);
      expect(
        afterUserChoice.read(canvasChannelNotifierProvider).mode,
        previousMode,
      );
    });
  }

  test(
    'rapid changes write in order; a failed write does not break later saves',
    () async {
      final storage = _SlowStorage();
      final container = _container(storage, 1);
      addTearDown(container.dispose);
      final notifier = container.read(canvasChannelNotifierProvider.notifier);
      final a = notifier.set(const ChannelSettings(mode: ChannelMode.off));
      final b = notifier.set(const ChannelSettings(level: ChannelLevel.soft));
      final c = notifier.set(
        const ChannelSettings(
          mode: ChannelMode.fixed,
          fixed: ChannelTheme.pelagic,
          seed: 77,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(storage.calls, 1);
      expect(container.read(canvasChannelNotifierProvider).seed, 77);
      storage.gate.complete();
      await Future.wait([a, b, c]);
      expect(storage.calls, 3);
      final restored = _container(storage, 2);
      addTearDown(restored.dispose);
      expect(
        restored.read(canvasChannelNotifierProvider),
        const ChannelSettings(
          mode: ChannelMode.fixed,
          fixed: ChannelTheme.pelagic,
          seed: 2,
        ),
      );
    },
  );
}
