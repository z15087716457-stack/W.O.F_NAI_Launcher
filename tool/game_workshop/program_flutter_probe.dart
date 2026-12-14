// Isolated Windows debug entry point. No launcher startup, user profile or Pi.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/game_package.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/game_designer.dart';
import 'package:nai_launcher/data/services/game_narration.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart';
import 'probe_recording.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/wiring/game_examples.dart';
import 'package:nai_launcher/presentation/wiring/game_program_viewport.dart';
import 'package:nai_launcher/presentation/providers/work_library_provider.dart';

class _Click extends CachingAssetBundle {
  _Click(this.action);
  final String action;

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final html = await rootBundle.loadString(key);
    if (!key.endsWith('workshop_host.html')) return html;
    return html.replaceFirst('  execute(null)', '''
      execute(null).then(()=>{
        $action
      })''');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final dir = Directory(env['NAI_STUDIO_SANDBOX']!);
  final log = File('${dir.path}/result.log');
  void report(Object line) =>
      log.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  FlutterError.onError = (e) => report(e.toString());
  Timer(const Duration(seconds: 90), () {
    report('timeout');
    exit(1);
  });
  final db = WorkLibraryService(dir);
  final receiver = env['WOF_RECEIVE'] == '1';
  final narrator = GameNarration(db);
  const dialogue = '船靠岸了。';
  final audio = receiver ? null : await narrator.render(dialogue);
  if (audio != null) {
    final header = await audio.openRead(0, 4).first;
    if (String.fromCharCodes(header) != 'RIFF' ||
        (await narrator.render(dialogue))?.path != audio.path) {
      throw StateError('Recording');
    }
    report('local narration wave bytes=${await audio.length()} reused=1');
  } else if (!receiver) {
    report('local narration unavailable');
  }
  final shop = env['WOF_SAMPLE']!.endsWith('quay.wof.json');
  final field = shop ? 'price' : 'target', value = shop ? '21' : '5';
  final first = shop
      ? '''root.querySelector('button[data-action="0"]').click();'''
      : 'root.querySelector("button").click();';
  final actions = [
    shop
        ? '''root.querySelector('button[data-action="edit:0"]').click();
             const edit=setInterval(()=>{
               const price=root.querySelector("[name=price]");
               if(price&&!root.inert){clearInterval(edit);price.value="$value";$first}
             },30);'''
        : 'root.querySelector("[name=$field]").value="$value";$first',
    first,
    shop ? first : 'root.querySelectorAll("button")[1].click();',
  ];
  final parcel = File('${dir.path}/shop.wofgame');
  final recordingFile = File('${dir.path}/sound.wofgame');
  final GameProject draft;
  GameSession? session;
  if (receiver) {
    final data = await readGamePackage(await parcel.readAsBytes());
    if (db.drafts().isNotEmpty ||
        data.game.program!.editors.isNotEmpty ||
        db.inspectPackage(data) != GameImport.fresh) {
      throw StateError('Expected clean player');
    }
    final work = await db.installGame(data);
    session = db.startGame(work);
    draft = session.project;
    report(
      'Fresh installation: ${data.images.length} images, drafts=${db.drafts().length}, scripts=${draft.program!.editors.length} editors.',
    );
    final recordingData = await readGamePackage(
      await recordingFile.readAsBytes(),
    );
    final track = db.startGame(await db.installGame(recordingData));
    final file = db.audioFile(track.project.soundIds.single);
    if (await file.length() != 15 * 1024 * 1024) throw StateError('Short WAV');
    final mixer = SoLoudTextSoundscapeBackend();
    final play = await mixer.loadGameTrack(GameTrack.voice, file.path);
    if (play == null) {
      report('Native output unavailable');
    } else {
      final stop = play();
      await Future<void>.delayed(const Duration(milliseconds: 140));
      stop();
      report(
        'Native playback started and stopped: ${await file.length()} WAV bytes',
      );
    }
    await mixer.dispose();
  } else {
    draft = shop
        ? await workshopSamples(db).last.open()
        : GameProgram.fromSource(File(env['WOF_SAMPLE']!).readAsStringSync());
    db.saveDraft(draft);
  }
  final pictures = draft.artworkIds.length;
  if (shop && !receiver && pictures != 8) {
    throw StateError('Missing artwork: $pictures');
  }
  final step = ValueNotifier(
    receiver
        ? 1
        : shop
        ? -1
        : 0,
  );
  report(draft.title);
  runApp(
    ProviderScope(
      overrides: [workLibraryProvider.overrideWithValue(db)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Consumer(
            builder: (_, ref, child) {
              final surface = ref.watch(programSurfaceProvider);
              return ValueListenableBuilder<int>(
                valueListenable: step,
                builder: (_, index, child) {
                  final author = index <= 0;
                  final program = author
                      ? draft.program!
                      : session!.project.program!;
                  final state = author
                      ? program.settings
                      : session!.visit(session!.head).frame.custom!;
                  report('page $index');
                  return DefaultAssetBundle(
                    key: ValueKey(index),
                    bundle: _Click(
                      index < 0
                          ? '''root.querySelector('[data-picture]').click();'''
                          : shop
                          ? '''if(Array.from(root.querySelectorAll('.icon img,.item img')).filter(i=>i.src.startsWith('data:image/')).length===6){${actions[index]}}'''
                          : actions[index],
                    ),
                    child: surface(
                      script: author ? program.author : program.player,
                      state: state,
                      chooseArtwork: author
                          ? () async {
                              final image = await rootBundle.load(
                                'assets/channel_thumbs/searail.webp',
                              );
                              return db.storeArtwork(
                                image.buffer.asUint8List(
                                  image.offsetInBytes,
                                  image.lengthInBytes,
                                ),
                              );
                            }
                          : null,
                      settings: author ? {} : program.settings,
                      commit: (change) {
                        report(change.label);
                        if (author) {
                          program.settings = change.state;
                          db.saveDraft(draft);
                          if (index < 0) {
                            if (draft.artworkIds.length != pictures + 1) {
                              exit(4);
                            }
                            Timer(
                              const Duration(milliseconds: 350),
                              () => step.value++,
                            );
                            return true;
                          }
                          // Hand back to another designer session without local draft ids.
                          final handback = GameProgram.fromSource(
                            GameProgram.source(db.drafts().single),
                          );
                          db.saveDraft(handback);
                          session = db.startGame(db.publishGame(handback));
                        } else {
                          final before = session!;
                          db.advanceProgram(before, before.head, change);
                          final run = session = db.resumeGame(before.id);
                          final current = run.visit(run.head).frame.custom!;
                          report('edition ${run.edition} / $current');
                          final ok = shop
                              ? current['spent'] == index * 21
                              : run.project.program!.settings['target'] == 5 &&
                                    current['phase'] == (index == 1 ? 2 : 5);
                          if (!ok || run.visits.length != index + 1) {
                            exit(2);
                          }
                        }
                        Timer(const Duration(milliseconds: 350), () async {
                          if (index == 2) {
                            if (receiver) {
                              db.close();
                              final clean = WorkLibraryService(dir);
                              final continued = clean.resumeGame(session!.id);
                              if (continued
                                          .visit(continued.head)
                                          .frame
                                          .custom?['spent'] !=
                                      42 ||
                                  clean.gameTurns().length != 2) {
                                exit(6);
                              }
                              report(
                                'Player reopened. Two purchases, total 42. No creator workspace.',
                              );
                              clean.close();
                              report('PASS');
                              exit(0);
                            }
                            if (shop) {
                              final game = session!.project;
                              await parcel.writeAsBytes(
                                (await db.packGame(
                                  game,
                                  session!.edition,
                                )).bytes,
                                flush: true,
                              );
                              final sound = GameProject.blank('声音');
                              final voice = await db.storeAudio(
                                recording(),
                                'wav',
                              );
                              sound.addScene('测试')
                                ..body = '母带'
                                ..sounds[GameTrack.voice] = voice;
                              await recordingFile.writeAsBytes(
                                (await db.packGame(sound, 1)).bytes,
                                flush: true,
                              );
                              report('Exported custom player and WAV fixture');
                            }
                            final trace = await rehearseGameProgram(
                              draft.program!,
                              [
                                {'id': shop ? '0' : '2'},
                                {'id': shop ? '0' : '3'},
                              ],
                              NaiAgentCancellation(),
                            );
                            report(
                              'Rehearsal ${trace["played"]} / ${trace["history"]} / ${trace["state"]}',
                            );
                            final result = trace['state'];
                            if (trace['played'] != true ||
                                trace['history'].length != 2 ||
                                (shop
                                    ? result['spent'] != 42
                                    : result['phase'] != 5) ||
                                db.resumeGame(session!.id).visits.length != 3) {
                              exit(3);
                            }
                            if (shop) {
                              final designer = GameDesigner(
                                db,
                                draft.id,
                                WorkshopBuffer(),
                                rehearse: rehearseGameProgram,
                              );
                              final data = await designer.trial(draft, {
                                'mode': 'start',
                                'pause': true,
                                'steps': [
                                  {'id': 'detail:0'},
                                  {'id': '0'},
                                ],
                              }, NaiAgentCancellation());
                              final saved = db.trial(draft.id, data['trial'])!;
                              if (saved.cursor != 2 ||
                                  saved.run.visits.length != 2 ||
                                  saved.steps[1].view['detail'] != '0' ||
                                  saved.current.frame.custom!['spent'] != 21) {
                                exit(4);
                              }
                              final replay = await designer.trial(draft, {
                                'mode': 'replay',
                                'trial': saved.id,
                                'steps': [
                                  {'id': '0'},
                                ],
                              }, NaiAgentCancellation());
                              final fresh = db.trial(
                                draft.id,
                                replay['trial'],
                              )!;
                              if (fresh.run.visits.length != 3 ||
                                  fresh.current.frame.custom!['spent'] != 42 ||
                                  db
                                          .trial(draft.id, saved.id)!
                                          .current
                                          .frame
                                          .custom!['spent'] !=
                                      21 ||
                                  db.resumeGame(session!.id).visits.length !=
                                      3) {
                                exit(5);
                              }
                              report(
                                'Rehearsal handoff / detail:0 / 21 / replay 42 / public 42',
                              );
                            }
                            db.close();
                            report('PASS');
                            exit(0);
                          }
                          step.value++;
                        });
                        return true;
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    ),
  );
}
