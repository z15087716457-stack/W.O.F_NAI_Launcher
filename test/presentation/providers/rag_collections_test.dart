import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/rag/rag_client.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/core/rag/rag_text_search.dart';
import 'package:nai_launcher/core/rag/rag_gallery_search.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_rag.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_inventory.dart';
import '../../helpers/rag_test_python.dart';

const _worker = r'''
import sys,json,threading
lock=threading.Lock();sources={};suspended=False;slow=False;configures=0;starts=0
def emit(v):
 with lock:print(json.dumps(v),flush=True)
def status():
 tags=sources.get('tags',{'indexed':0,'total':0,'complete':False})
 return {**tags,'sources':sources,'jobs':[],'suspended':suspended}
emit({'event':'ready','protocol':1})
for line in sys.stdin:
 r=json.loads(line);op=r['op'];p=r.get('params',{});source=p.get('source','tags')
 if op=='shutdown':break
 if op=='cancel':continue
 i=r['id']
 if op=='configure':
  configures+=1
  sources={s:{'indexed':8,'total':8,'complete':True,'partial':False,'building':False,'paused':False,'auto_update_allowed':False} for s in p['sources']};result=status()
 elif op=='status':
  result=status()
  if slow:threading.Timer(.2,emit,args=[{'id':i,'result':result}]).start();continue
 elif op=='verification':
  sources[source].update(checking=p['active'],building=False)
  emit({'event':'index','source':source,'job_id':'check','phase':'checking' if p['active'] else 'complete',**sources[source]});result={}
 elif op=='upgrade_state':
  sources[source].update(upgrade_available=True,cleanup_only=True,legacy_bytes=1234,
   upgrade_pending=p['pending'],upgrade_failed=p.get('failed',False),auto_update_allowed=p['consented']);result={}
 elif op=='starts':result={'total':starts}
 elif op=='change':
  sources[source].update(indexed=6,complete=False,partial=True,sync_pending=True,paused=p.get('paused',False),
    auto_update_allowed=True,drift=p.get('drift',False));result={}
 elif op=='pending':
  sources[source].update(complete=False,sync_pending=True,auto_update_allowed=False)
  emit({'event':'index','source':source,'job_id':'pending','phase':'pending',**sources[source]});result={}
 elif op=='source_failed':
  sources[source].update(indexed=2,complete=False,error='rag_runtime_error',auto_update_allowed=False)
  emit({'event':'index','source':source,'job_id':'failed','phase':'error','code':'rag_runtime_error',**sources[source]});result={}
 elif op=='orphan_job':
  emit({'event':'index','source':source,'job_id':'gone','phase':'paused',**sources[source]});result={}
 elif op=='resume':emit({'id':i,'error':{'code':'job_missing'}});continue
 elif op=='preview':result={**sources[source],'plan_id':source,'documents':2,'tags':2,'total':8,'verify':p.get('verify')}
 elif op=='start':
  if p.get('automatic'):
   if sources[source].get('drift'):
    emit({'id':i,'error':{'code':'source_changed'}});continue
   if p.get('rebuild') or sources[source]['paused']:
    emit({'id':i,'error':{'code':'invalid_source'}});continue
   sources[source].update(complete=True,sync_pending=False,indexed=8,partial=False)
  starts+=1
  sources[source].pop('error',None)
  if source=='tags':sources[source].update(upgrade_available=False,upgrade_pending=False,upgrade_failed=False,cleanup_only=False)
  if p.get('rebuild'):
   sources[source]['building']=True;slow=True;result={'job_id':source}
  else:
   emit({'event':'index','source':source,'job_id':source,'phase':'complete',**sources[source]});result={'job_id':source}
 elif op=='clear':
  sources[source]={'indexed':0,'total':8,'complete':False,'building':False};result=sources[source]
 elif op=='suspend':suspended=True;result=status()
 elif op=='release':suspended=False;result={}
 elif op=='text_search':
  result={'items':[{'id':source+'-hit','title':'Saved','snippet':'rain','section':'article'}]}
  if p['query']=='delay':threading.Timer(.2,emit,args=[{'id':i,'result':result}]).start();continue
 elif op=='search':
  result={'items':[{'name':p['query'],'category':0,'post_count':configures,'aliases':p['existing']}]}
 elif op=='gallery_search':
  if p['query']=='fail':emit({'id':i,'error':{'code':'rag_runtime_error'}});continue
  with open(p['scope'],encoding='utf-8') as f:paths=json.load(f)
  result={'items':[{'id':'gallery-hit','path':paths[0],'channel':'visual'}] if paths else []}
  if p['query']=='delay':slow=True;threading.Timer(.2,emit,args=[{'id':i,'result':result}]).start();continue
 else:result={}
 emit({'id':i,'result':result})
''';

class _Settings extends RagSettingsController {
  @override
  RagSettings build() => RagSettings.fromJson({
    'version': 1,
    'enabled': true,
    'tagsEnabled': false,
    'wikiEnabled': false,
    'blocksEnabled': false,
    'galleryEnabled': false,
    'embedding': 'fixture',
    'python': ragTestPython()!,
  });
  @override
  Future<void> update(RagSettings value) async {
    state = value;
  }
}

class _Blocks extends PromptBlockLibraryNotifier {
  @override
  Future<PromptBlockLibraryState> build() async => PromptBlockLibraryState(
    blocks: [
      PromptBlock.create(
        id: 'saved',
        title: 'Storm',
        content: 'rain',
        thumbnail: 'C:/private/not-exported.png',
      ),
    ],
    folders: [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final python = ragTestPython();
  late Directory root;
  late ProviderContainer container;
  late RagController controller;
  late RagClient client;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('rag-collections-');
    container = ProviderContainer(
      overrides: [
        ragSettingsProvider.overrideWith(_Settings.new),
        promptBlockLibraryNotifierProvider.overrideWith(_Blocks.new),
        ragDirectoryProvider.overrideWithValue(() async => root),
        ragTagSemanticsPathsProvider.overrideWithValue(
          () async => (base: '', supplements: ''),
        ),
        ragSourcePathsProvider.overrideWithValue(
          () async => (catalog: 'fixture', runtime: '', wiki: 'fixture'),
        ),
        ragGalleryRootsProvider.overrideWithValue(() async => [root.path]),
        ragStatusTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 25),
        ),
        ragClientStarterProvider.overrideWithValue(
          ({required python, required directory}) async =>
              client = await RagClient.start(
                python: python,
                directory: directory,
                loadAsset: (name) async =>
                    name.endsWith('worker.py') ? _worker : '',
              ),
        ),
      ],
    );
    controller = container.read(ragControllerProvider.notifier);
    await controller.refresh();
  });
  tearDown(() async {
    await DesktopAppShutdownService.prepareBackgroundShutdown();
    container.dispose();
    await root.delete(recursive: true);
  });
  group(
    'collection routing with a real JSON child',
    () {
      test(
        'index folder measurement includes nested data and refreshes independently of the gallery',
        () async {
          final pool = await Directory(
            '${root.path}/indices/pool-v2/fixture',
          ).create(recursive: true);
          final rows = File('${pool.path}/pool.sqlite');
          await rows.writeAsBytes(List.filled(8192, 0));
          await File(
            '${pool.path}/vectors.usearch',
          ).writeAsBytes(List.filled(2048, 0));
          await File('${root.path}/other').writeAsBytes(List.filled(1024, 0));
          expect(
            await container.read(settingsIndexBytesProvider.future),
            10240,
          );
          await rows.writeAsBytes(List.filled(4096, 0));
          container.invalidate(settingsIndexBytesProvider);
          expect(await container.read(settingsIndexBytesProvider.future), 6144);
        },
      );

      test(
        'automatic recovery yields to plans, paused sources and GPU use, then rotates after drift',
        () async {
          await client.request('change', {'source': 'tags', 'drift': true});
          await client.request('change', {'source': 'wiki', 'paused': true});
          await client.request('change', {'source': 'gallery'});
          final manual = await controller.preview(source: RagSource.blocks);
          await controller.refresh(autoUpdate: true);
          expect((await client.request('starts'))['total'], 0);
          controller.discardPlan(manual['plan_id'] as String);
          await controller.suspendForGpu();
          await controller.refresh(autoUpdate: true);
          expect((await client.request('starts'))['total'], 0);
          await controller.releaseGpu();
          await controller.refresh(autoUpdate: true);
          final status = container.read(ragControllerProvider);
          expect(status.pending, isTrue);
          expect(status.available, isTrue);
          for (final source in RagSource.values) {
            expect(status.forSource(source).error, isNull);
          }
          await controller.refresh(autoUpdate: true);
          await Future<void>.delayed(Duration.zero);
          expect((await client.request('starts'))['total'], 1);
          final after = container.read(ragControllerProvider);
          expect(after.forSource(RagSource.gallery).complete, isTrue);
          expect(after.forSource(RagSource.wiki).phase, 'paused');
          expect(after.anyBusy, isFalse);
          expect(after.pending, isTrue);
        },
      );

      test(
        'pending terminal event releases the job and never blocks search',
        () async {
          await client.request('pending');
          await Future<void>.delayed(Duration.zero);
          final status = container.read(ragControllerProvider);
          expect(status.pending, isTrue);
          expect(status.error, isNull);
          expect(status.available, isTrue);
          expect(status.jobId, isNull);
          expect(status.anyBusy, isFalse);
        },
      );

      test(
        'a failed build survives heartbeats and retry keeps existing records',
        () async {
          await client.request('source_failed', {'source': 'wiki'});
          await controller.refresh(autoUpdate: true);
          final failed = container
              .read(ragControllerProvider)
              .forSource(RagSource.wiki);
          expect(failed.error, 'rag_runtime_error');
          expect(failed.phase, 'error');
          expect(failed.indexed, 2);
          expect(failed.indexError, 'rag_runtime_error');
          expect(failed.operationError, isNull);
          expect(failed.available, isTrue);
          expect((await client.request('starts'))['total'], 0);
          await controller.resume(source: RagSource.wiki);
          await Future<void>.delayed(Duration.zero);
          final resumed = container
              .read(ragControllerProvider)
              .forSource(RagSource.wiki);
          expect(resumed.error, isNull);
          expect(resumed.busy, false);
          expect(resumed.indexed, 2);
          expect((await client.request('starts'))['total'], 1);
        },
      );

      test(
        'a stale paused job creates a continuation instead of staying busy forever',
        () async {
          await client.request('orphan_job', {'source': 'wiki'});
          await Future<void>.delayed(Duration.zero);
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .jobId,
            'gone',
          );
          await controller.resume(source: RagSource.wiki);
          await Future<void>.delayed(Duration.zero);
          final resumed = container
              .read(ragControllerProvider)
              .forSource(RagSource.wiki);
          expect(resumed.indexed, 8);
          expect(resumed.busy, false);
          expect(resumed.error, isNull);
          expect((await client.request('starts'))['total'], 1);
        },
      );

      test(
        'old tag cleanup resumes only after consent and stops retrying a failure',
        () async {
          await controller.refresh();
          await client.request('upgrade_state', {
            'pending': false,
            'consented': false,
          });
          await controller.refresh(autoUpdate: true);
          expect((await client.request('starts'))['total'], 0);
          var tags = container.read(ragControllerProvider);
          expect(tags.upgradeAvailable, true);
          expect(tags.cleanupOnly, true);
          expect(tags.details['legacy_bytes'], 1234);
          expect(tags.available, true);
          final plan = await controller.preview();
          expect(plan['cleanup_only'], true);
          controller.discardPlan(plan['plan_id'] as String);
          final session = container.read(settingsRagSessionProvider.notifier);
          await session.preview(SettingsRagSourceKind.tags);
          final confirmation = container.read(settingsRagSessionProvider).plan!;
          expect(confirmation.total, 2);
          expect(confirmation.upgrade, true);
          expect(confirmation.cleanupOnly, true);
          expect(confirmation.legacyBytes, 1234);
          session.cancelPlan();
          await session.preview(SettingsRagSourceKind.tags, rebuild: true);
          expect(
            container.read(settingsRagSessionProvider).plan!.cleanupOnly,
            false,
          );
          session.cancelPlan();

          await client.request('upgrade_state', {
            'pending': true,
            'consented': true,
          });
          await controller.refresh(autoUpdate: true);
          await Future<void>.delayed(Duration.zero);
          expect((await client.request('starts'))['total'], 1);
          expect(container.read(ragControllerProvider).upgradeAvailable, false);
          await client.request('upgrade_state', {
            'pending': false,
            'consented': true,
            'failed': true,
          });
          await controller.refresh(autoUpdate: true);
          expect((await client.request('starts'))['total'], 1);
          tags = container.read(ragControllerProvider);
          expect(tags.upgradeFailed, true);
          expect(tags.available, true);
          expect(tags.error, isNull);
          expect(tags.forSource(RagSource.wiki).upgradeAvailable, false);
        },
      );

      test(
        'verification stays busy across heartbeat, completion clears it',
        () async {
          await client.request('verification', {
            'source': 'wiki',
            'active': true,
          });
          await Future<void>.delayed(Duration.zero);
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .phase,
            'checking',
          );
          expect(container.read(ragControllerProvider).anyBusy, true);
          await controller.refresh();
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .phase,
            'checking',
          );
          expect(container.read(ragControllerProvider).anyBusy, true);
          await client.request('verification', {
            'source': 'wiki',
            'active': false,
          });
          await Future<void>.delayed(Duration.zero);
          expect(container.read(ragControllerProvider).anyBusy, false);
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .phase,
            'ready',
          );
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .jobId,
            isNull,
          );
        },
      );
      test(
        'discarded and consumed plans cannot start or clear a live index',
        () async {
          final plan = await controller.preview(source: RagSource.wiki);
          controller.discardPlan(plan['plan_id'] as String);
          await expectLater(
            controller.start(
              plan['plan_id'] as String,
              rebuild: true,
              source: RagSource.wiki,
            ),
            throwsA(isA<RagException>()),
          );
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .indexed,
            8,
          );
          final next = await controller.preview(source: RagSource.wiki);
          await controller.start(
            next['plan_id'] as String,
            source: RagSource.wiki,
          );
          await expectLater(
            controller.start(
              next['plan_id'] as String,
              rebuild: true,
              source: RagSource.wiki,
            ),
            throwsA(isA<RagException>()),
          );
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .indexed,
            8,
          );
        },
      );
      test('a plan cannot be used for another collection', () async {
        final plan = await controller.preview(source: RagSource.wiki);
        await expectLater(
          controller.start(
            plan['plan_id'] as String,
            rebuild: true,
            source: RagSource.blocks,
          ),
          throwsA(isA<RagException>()),
        );
        expect(
          container
              .read(ragControllerProvider)
              .forSource(RagSource.blocks)
              .indexed,
          8,
        );
      });
      test(
        'gallery transport uses an ephemeral scope and independent status',
        () async {
          final manual = await controller.preview(source: RagSource.gallery);
          expect(manual['verify'], isTrue);
          final incremental = await controller.preview(
            source: RagSource.gallery,
            verify: false,
          );
          expect(incremental['verify'], isFalse);
          final result = await controller.searchGallery(
            query: 'private-gallery-query',
            allowed: ['${root.path}/image.png'],
            mode: RagGalleryMode.visual,
            cancellation: RagCancellation(),
          );
          expect(result.single.path, '${root.path}/image.png');
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.gallery)
                .searching,
            0,
          );
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .indexed,
            8,
          );
          expect(
            await Directory('${root.path}/search-scopes').list().toList(),
            isEmpty,
          );
          expect(
            await File(
              '${root.path}/sources/gallery-roots.json',
            ).readAsString(),
            isNot(contains('private-gallery-query')),
          );
        },
      );
      test(
        'retired off flags cannot hide built indexes or start new builds',
        () async {
          final state = container.read(ragControllerProvider);
          expect(state.runtimeReady, isTrue);
          for (final source in RagSource.values) {
            expect(state.forSource(source).available, isTrue);
          }
          await controller.refresh(autoUpdate: true);
          expect((await client.request('starts'))['total'], 0);
          final result = await controller.searchText(
            RagTextQuery(source: RagSource.blocks, query: 'storm'),
            cancellation: RagCancellation(),
          );
          expect(result.single.id, 'blocks-hit');
          final raw = await File(
            '${root.path}/sources/blocks.json',
          ).readAsString();
          expect(raw, contains('rain'));
          expect(raw, isNot(contains('not-exported')));
        },
      );
      test(
        'a queued heartbeat timeout cannot fail an active gallery search',
        () async {
          await controller.preview(source: RagSource.gallery);
          final search = controller.searchGallery(
            query: 'delay',
            allowed: ['${root.path}/image.png'],
            cancellation: RagCancellation(),
          );
          for (var attempt = 0; attempt < 30; attempt++) {
            if (container
                    .read(ragControllerProvider)
                    .forSource(RagSource.gallery)
                    .searching >
                0) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          await controller.refresh();
          final status = container
              .read(ragControllerProvider)
              .forSource(RagSource.gallery);
          expect(status.available, isTrue);
          expect(status.error, isNull);
          expect(await search, hasLength(1));
        },
      );
      test(
        'a queued heartbeat timeout cannot fail background indexing',
        () async {
          final plan = await controller.preview(source: RagSource.wiki);
          await controller.start(
            plan['plan_id'] as String,
            source: RagSource.wiki,
            rebuild: true,
          );
          expect(container.read(ragControllerProvider).anyBusy, isTrue);
          await controller.refresh();
          final status = container.read(ragControllerProvider);
          expect(status.forSource(RagSource.wiki).busy, isTrue);
          expect(status.forSource(RagSource.wiki).indexed, 8);
          expect(status.forSource(RagSource.wiki).error, isNull);
          expect(status.forSource(RagSource.blocks).error, isNull);
        },
      );
      test(
        'gallery failures stay errors instead of pretending to be empty successful results',
        () async {
          await controller.preview(source: RagSource.gallery);
          await expectLater(
            controller.searchGallery(
              query: 'fail',
              allowed: ['${root.path}/image.png'],
              cancellation: RagCancellation(),
            ),
            throwsA(isA<RagException>()),
          );
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.gallery)
                .error,
            'rag_runtime_error',
          );
        },
      );
      test(
        'a completion in the same frame as start cannot leave a phantom build',
        () async {
          final plan = await controller.preview(source: RagSource.wiki);
          await controller.start(
            plan['plan_id'] as String,
            source: RagSource.wiki,
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final state = container
              .read(ragControllerProvider)
              .forSource(RagSource.wiki);
          expect(state.busy, isFalse);
          expect(state.jobId, isNull);
          expect(state.complete, isTrue);
        },
      );
      test(
        'cancellation and counters belong only to the querying source',
        () async {
          final cancellation = RagCancellation();
          final search = controller.searchText(
            RagTextQuery(source: RagSource.wiki, query: 'delay'),
            cancellation: cancellation,
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
          final state = container.read(ragControllerProvider);
          expect(state.searching, 0);
          expect(state.forSource(RagSource.wiki).searching, 1);
          expect(state.forSource(RagSource.blocks).searching, 0);
          cancellation.cancel();
          expect(await search, isEmpty);
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .searching,
            0,
          );
        },
      );
      test(
        'clearing Wiki preserves blocks; GPU suspension covers every source',
        () async {
          await controller.clear(source: RagSource.wiki);
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.wiki)
                .indexed,
            0,
          );
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.blocks)
                .indexed,
            8,
          );
          await controller.suspendForGpu();
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.blocks)
                .available,
            isFalse,
          );
          expect(
            await controller.searchText(
              RagTextQuery(source: RagSource.blocks, query: 'storm'),
              cancellation: RagCancellation(),
            ),
            isEmpty,
          );
          await controller.releaseGpu();
          expect(
            container
                .read(ragControllerProvider)
                .forSource(RagSource.blocks)
                .available,
            isTrue,
          );
        },
      );
      test(
        'disabling semantic search stops queries and retains saved snapshots',
        () async {
          await container
              .read(ragSettingsProvider.notifier)
              .update(
                container.read(ragSettingsProvider).copyWith(enabled: false),
              );
          expect(
            await controller.searchText(
              RagTextQuery(source: RagSource.blocks, query: 'storm'),
              cancellation: RagCancellation(),
            ),
            isEmpty,
          );
          expect(
            await File('${root.path}/sources/blocks.json').exists(),
            isTrue,
          );
          await controller.refresh();
        },
      );
    },
    skip: python == null
        ? 'Set RAG_TEST_PYTHON or create .dart_tool/rag-runtime/venv for isolated process integration'
        : false,
  );
}
