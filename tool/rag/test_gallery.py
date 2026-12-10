import hashlib
import json
from pathlib import Path
import sqlite3
import tempfile
import threading
import unittest
from unittest.mock import Mock, patch
from PIL import Image, PngImagePlugin
from gallery import GalleryEngine, GallerySources, image_stamp, load_image
from test_rag import FakeModels


class GalleryModels(FakeModels):
    def __init__(self,root):
        super().__init__();self.embedding_path=str(root);self.images=0;self.reranked=[]
    def embed_images(self,images,text=''):
        import numpy as np
        self.images+=len(images)
        result=np.zeros((len(images),768),dtype=np.float32)
        for i,image in enumerate(images):
            result[i,:3]=image.resize((1,1)).getpixel((0,0))
            result[i]/=max(np.linalg.norm(result[i]),1)
        return result
    def rerank(self,query,documents,negative=False,purpose='tags'):
        self.reranked.extend(documents)
        raise AssertionError('Retired reranker must not be called')


class GalleryTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
        self.library=self.root/'图库';self.library.mkdir()
        self.database=self.root/'gallery.sqlite';self.roots=self.root/'roots.json'
        self.roots.write_text(json.dumps({'version':1,'roots':[str(self.library)]}),encoding='utf-8')
        db=sqlite3.connect(self.database)
        db.executescript('''CREATE TABLE gallery_images(id INTEGER PRIMARY KEY,file_path TEXT,is_deleted INTEGER,file_size INTEGER DEFAULT 0,modified_at INTEGER DEFAULT 0);
          CREATE TABLE gallery_metadata(image_id INTEGER PRIMARY KEY,prompt TEXT,positive_prompt_text TEXT,negative_prompt TEXT,
          model TEXT,sampler TEXT,steps INTEGER,cfg_scale REAL,seed INTEGER,width INTEGER,height INTEGER,
          software TEXT,source TEXT,raw_json TEXT,has_metadata INTEGER);''')
        for i,color in enumerate(('red','blue','green'),1):
            path=self.library/f'{i}.png';info=PngImagePlugin.PngInfo();info.add_text('private-preserve','untouched')
            Image.new('RGB',(32,24),color).save(path,pnginfo=info)
            db.execute('INSERT INTO gallery_images(id,file_path,is_deleted) VALUES(?,?,0)',(i,str(path)))
            db.execute('INSERT INTO gallery_metadata VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
              (i,'umbrella' if i==1 else 'beach','umbrella' if i==1 else 'beach','rain','nai-diffusion-4' if i<3 else 'other',
               'k_euler',28,5.0,1,32,24,'NovelAI' if i<3 else 'Other','', 'private_raw_never_export',1))
        self.broken=self.library/'bad.png';self.broken.write_bytes(b'broken')
        db.execute('INSERT INTO gallery_images(id,file_path,is_deleted) VALUES(4,?,0)',(str(self.broken),))
        outside=self.root/'outside.png';Image.new('RGB',(4,4),'red').save(outside)
        db.execute('INSERT INTO gallery_images(id,file_path,is_deleted) VALUES(5,?,0)',(str(outside),))
        db.execute('INSERT INTO gallery_images(id,file_path,is_deleted) VALUES(6,?,1)',(str(self.library/'deleted.png'),))
        db.commit();db.close()
        self.models=GalleryModels(self.root)
        self.engine=GalleryEngine(self.root/'index',self.models,self.database,self.roots)
    def tearDown(self):self.engine.close();self.temp.cleanup()
    def build(self):return list(self.engine.build(self.engine.preview()['plan_id'],lambda:False))
    def change(self, sql, args=()):
        db = sqlite3.connect(self.database)
        try:
            with db:
                db.execute(sql, args)
        finally:
            db.close()

    def update(self, verify=False):
        return list(self.engine.build(self.engine.preview(verify=verify)['plan_id'], lambda: False))

    def search(self,mode='mixed',paths=None,image=''):
        return self.engine.search('umbrella',paths,image,mode,20,lambda:False)['items']
    def test_preview_is_read_only_and_separates_counts(self):
        original=hashlib.sha256(self.database.read_bytes()).hexdigest()
        plan=self.engine.preview()
        self.assertEqual(plan['images'],4);self.assertEqual(plan['parameter_chunks'],2)
        self.assertEqual(self.models.images,0);self.assertEqual(self.models.embedded,[])
        self.assertEqual(hashlib.sha256(self.database.read_bytes()).hexdigest(),original)
    def test_build_skips_corrupt_images_and_never_modifies_originals(self):
        original={p:hashlib.sha256(p.read_bytes()).hexdigest() for p in self.library.iterdir()}
        self.build();status=self.engine.status()
        self.assertEqual(status['visual_indexed'],3);self.assertEqual(status['skipped'],1)
        self.assertEqual(status['parameters_indexed'],2);self.assertTrue(status['complete'])
        self.assertEqual(original,{p:hashlib.sha256(p.read_bytes()).hexdigest() for p in self.library.iterdir()})
    def test_visual_search_does_not_call_text_reranker(self):
        self.build();hits=self.search('visual')
        self.assertEqual({item['id'] for item in hits},{'1','2','3'})
        self.assertEqual(self.models.reranked,[])
    def test_parameter_search_indexes_only_nai_and_never_raw_json(self):
        self.build();hits=self.search('parameters')
        self.assertEqual({item['id'] for item in hits},{'1','2'})
        self.assertEqual(self.models.reranked,[])
        self.assertFalse(any('private_raw_never_export' in text for text in self.models.reranked))
    def test_scope_is_enforced_before_visual_and_parameter_ranking(self):
        self.build();path=str(self.library/'2.png')
        hits=self.search(paths=[path]);self.assertEqual([item['id'] for item in hits],['2'])
        self.assertEqual(self.search(paths=[]),[])
    def test_deleted_or_changed_picture_does_not_return_stale_visual_vector(self):
        self.build();Image.new('RGB',(100,100),'yellow').save(self.library/'1.png')
        db=sqlite3.connect(self.database);db.execute('UPDATE gallery_images SET is_deleted=1 WHERE id=2');db.commit();db.close()
        self.assertEqual([item['id'] for item in self.search('visual')],['3'])
    def test_image_query_excludes_itself_and_never_goes_to_qwen(self):
        self.build();hits=self.engine.search('',None,str(self.library/'1.png'),'mixed',20,lambda:False)['items']
        self.assertNotIn('1',[item['id'] for item in hits]);self.assertEqual(self.models.reranked,[])
    def test_combined_query_excludes_reference_from_parameter_results_too(self):
        self.build();hits=self.engine.search('umbrella',None,str(self.library/'1.png'),'mixed',20,lambda:False)['items']
        self.assertNotIn('1',[item['id'] for item in hits])
    def test_incremental_build_reuses_unchanged_image_vectors(self):
        self.build();count=self.models.images;self.models.embedded.clear();self.build()
        self.assertEqual(self.models.images,count);self.assertEqual(self.models.embedded,[])
    def test_incremental_update_skips_unrelated_rows_and_touches_only_changed_image(self):
        self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=4')
        self.build()
        signature = self.engine.signature()
        catalogue = self.engine.sources.catalogue()
        self.change('CREATE TABLE favorites(image_id INTEGER)')
        self.change('INSERT INTO favorites VALUES(1)')
        self.change("UPDATE gallery_metadata SET raw_json='different irrelevant content' WHERE image_id=1")
        self.assertEqual(signature, self.engine.signature())
        self.assertIs(self.engine.sources.catalogue(), catalogue)
        self.assertTrue(self.engine.status()['complete'])
        path = self.library / '2.png'
        Image.new('RGB', (32, 24), 'yellow').save(path)
        self.change('UPDATE gallery_images SET file_size=?,modified_at=? WHERE id=2',
                    (path.stat().st_size, path.stat().st_mtime_ns // 1000000))
        with patch('gallery.image_stamp', wraps=image_stamp) as stamps:
            self.update()
        self.assertEqual({call.args[0] for call in stamps.call_args_list}, {str(path)})
        self.assertTrue(self.engine.status()['complete'])
        self.assertEqual(self.models.images, 4)

        self.change("UPDATE gallery_metadata SET positive_prompt_text='new prompt' WHERE image_id=2")
        self.models.embedded.clear()
        with patch('gallery.image_stamp', side_effect=AssertionError('Unchanged image was checked')):
            self.update()
        self.assertEqual(len(self.models.embedded), 1)
        self.assertIn('new prompt', self.models.embedded[0])

        self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=2')
        self.update()
        self.assertEqual(self.engine.status()['visual_indexed'], 2)
        self.assertEqual(self.engine.status()['parameters_indexed'], 1)

    def test_manual_and_first_process_update_recheck_file_changes_outside_database(self):
        self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=4')
        self.build()
        path = self.library / '1.png'
        Image.new('RGB', (45, 37), 'yellow').save(path)
        self.update()
        self.assertEqual(self.models.images, 3)
        self.assertNotIn('1', {hit['id'] for hit in self.search('visual')})
        self.update(verify=True)
        self.assertEqual(self.models.images, 4)
        self.assertIn('1', {hit['id'] for hit in self.search('visual')})
        self.engine.close()
        self.engine = GalleryEngine(self.root/'index', self.models, self.database, self.roots)
        self.update()  # Existing checkpoint is reusable.
        self.assertEqual(self.models.images, 4)
        Image.new('RGB', (51, 34), 'blue').save(path)
        self.engine.close()
        self.engine = GalleryEngine(self.root/'index', self.models, self.database, self.roots)
        self.update()
        self.assertEqual(self.models.images, 5)

    def test_removed_root_never_returns_old_images(self):
        self.build();self.roots.write_text(json.dumps({'version':1,'roots':[]}))
        self.assertEqual(self.search(),[])
    def test_partial_build_and_reopen_are_searchable(self):
        plan=self.engine.preview();generator=self.engine.build(plan['plan_id'],lambda:False);next(generator);generator.close()
        self.assertTrue(self.search('visual'));self.engine.close()
        self.engine=GalleryEngine(self.root/'index',self.models,self.database,self.roots)
        self.assertTrue(self.search('visual'));self.assertFalse(self.engine.status()['complete'])
    def test_pause_clear_and_cancel_apply_to_both_indices(self):
        self.build();self.engine.set_paused(True);self.assertTrue(self.engine.status()['paused'])
        self.engine.set_paused(False);self.assertFalse(self.engine.status()['paused'])
        with self.assertRaisesRegex(ValueError,'cancelled'):
            self.engine.search('rain',None,'','visual',20,lambda:True)
        self.engine.clear();self.assertEqual(self.engine.status()['indexed'],0)
        self.assertEqual(self.engine.sources.document_count(),4)
    def test_progress_callback_survives_visual_and_parameter_build_batches(self):
        events=[]
        plan=self.engine.preview()
        batches=list(self.engine.build(plan['plan_id'],lambda:False,progress=events.append))
        self.assertTrue(events)
        self.assertGreaterEqual(len(batches),2)
        status=self.engine.status()
        self.assertTrue(status['complete'])
        self.assertEqual(status['visual_indexed'],3)
        self.assertGreater(status['parameters_indexed'],0)
        processed=[event['processed'] for event in events]
        self.assertEqual(processed,sorted(processed))

    def test_worker_completes_gallery_build_with_its_progress_callback(self):
        from worker import Worker
        worker=Worker();worker.models=self.models
        worker.engines={'gallery':self.engine}
        token=threading.Event()
        plan=worker.execute('preview',{'source':'gallery'},token)
        job=worker.execute('start',{'source':'gallery','plan_id':plan['plan_id']},token)['job_id']
        events=[]
        with patch('worker.emit',side_effect=events.append):
            for _ in range(30):
                if job not in worker.jobs:break
                worker._step(job)
        self.assertNotIn(job,worker.jobs)
        self.assertNotIn('error',[event['phase'] for event in events])
        self.assertEqual(events[-1]['phase'],'complete')
        self.assertTrue(events[-1]['complete'])
        self.assertGreater(events[-1]['parameters_indexed'],0)

    def test_worker_defers_gallery_checkpoint_and_flushes_on_quiet_pause_and_close(self):
        from pool import VectorPool
        from worker import Worker
        pool = VectorPool(self.root/'shared', self.models.fingerprint)
        self.engine.close()
        self.engine = GalleryEngine(self.root/'index', self.models, self.database, self.roots, pool=pool)
        worker = Worker()
        worker.pool = pool
        worker.models = Mock()
        worker.engines = {'gallery': self.engine}
        token = threading.Event()

        def build():
            plan = worker.execute('preview', {'source': 'gallery', 'verify': False}, token)
            job = worker.execute('start', {'source': 'gallery', 'plan_id': plan['plan_id']}, token)['job_id']
            with patch('worker.emit'):
                while job in worker.jobs:
                    worker._step(job)
            return job

        try:
            build()
            self.assertTrue(pool.unsaved())
            self.assertIsNotNone(worker.checkpoint_due)
            worker._save_due_checkpoint()
            self.assertFalse(pool.unsaved())
            self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=2')
            job = build()
            self.assertTrue(pool.unsaved())
            worker.execute('pause', {'source': 'gallery', 'job_id': job}, token)
            self.assertFalse(pool.unsaved())
            self.change('UPDATE gallery_images SET is_deleted=0 WHERE id=2')
            build()
            self.assertTrue(pool.unsaved())
        finally:
            worker.close()
        reopened = VectorPool(self.root/'shared', self.models.fingerprint)
        try:
            self.assertEqual(len(reopened.ann), 5)
            self.assertFalse(reopened.unsaved())
        finally:
            reopened.close()

    def test_cancel_between_visual_and_parameter_batches_keeps_partial_index(self):
        cancelled=False;events=[]
        plan=self.engine.preview()
        generator=self.engine.build(plan['plan_id'],lambda:cancelled,progress=events.append)
        next(generator)
        cancelled=True
        self.assertEqual(list(generator),[])
        self.assertTrue(events)
        self.assertFalse(self.engine.status()['complete'])
        self.assertEqual(self.engine.status()['visual_indexed'],3)

    def test_bfloat_rounding_is_renormalized_before_storing_cosine_vectors(self):
        import numpy as np
        from models import Models
        result=Models._vectors(np.ones((2,768),dtype=np.float32)*.5001)
        np.testing.assert_allclose(np.linalg.norm(result,axis=1),1,atol=1e-6)
        with self.assertRaisesRegex(RuntimeError,'invalid_embeddings'):
            Models._vectors(np.zeros((1,768),dtype=np.float32))

    def _add_images(self, start_id, count):
        db = sqlite3.connect(self.database)
        paths = {}
        try:
            with db:
                for image_id in range(start_id, start_id + count):
                    path = self.library / f'extra_{image_id}.png'
                    Image.new('RGB', (24, 24), (image_id * 17 % 255, 80, 140)).save(path)
                    stat = path.stat()
                    db.execute(
                        'INSERT INTO gallery_images(id,file_path,is_deleted,file_size,modified_at) VALUES(?,?,0,?,?)',
                        (image_id, str(path), stat.st_size, stat.st_mtime_ns // 1000000),
                    )
                    paths[str(image_id)] = str(path)
        finally:
            db.close()
        return paths

    def test_resume_after_partial_pause_and_edit_skips_verified_and_uses_bulk_query(self):
        self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=4')
        self._add_images(10, 9)  # 3 existing + 9 extra = 12 valid images (> batch_size 8)
        plan = self.engine.preview(verify=False)
        gen = self.engine.build(plan['plan_id'], lambda: False)
        first = next(gen)
        self.assertEqual(first['visual_indexed'], 8)
        self.assertEqual(first['visual_checked'], 8)
        gen.close()

        # Source changes while paused (new image added); resume must reuse the 8 verified
        # owners in-process without re-stating them and load stored digests in 1 bulk query.
        added = self._add_images(20, 1)
        queries = []
        self.engine.visual.db.set_trace_callback(queries.append)
        try:
            with patch('gallery.image_stamp', wraps=image_stamp) as stamps:
                events = self.update(verify=False)
        finally:
            self.engine.visual.db.set_trace_callback(None)

        checked_paths = {call.args[0] for call in stamps.call_args_list}
        # Only the remaining 4 unindexed + 1 newly added image (5 total) should be stat'd.
        self.assertEqual(len(checked_paths), 5)
        self.assertIn(added['20'], checked_paths)
        select_scans = [
            sql for sql in queries
            if 'SELECT' in sql and 'pool_documents' in sql
        ]
        self.assertEqual(len(select_scans), 1)
        self.assertTrue(events)
        self.assertEqual(self.engine.status()['visual_indexed'], 13)
        self.assertTrue(self.engine.status()['complete'])

    def test_resume_after_reopen_encodes_unindexed_first_and_still_catches_external_edits(self):
        self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=4')
        self._add_images(10, 9)  # 12 valid images total
        plan = self.engine.preview(verify=False)
        gen = self.engine.build(plan['plan_id'], lambda: False)
        first = next(gen)
        self.assertEqual(first['visual_indexed'], 8)
        gen.close()
        self.engine.close()

        # Modify an already-indexed image on disk outside SQLite while closed.
        edited = self.library / '1.png'
        Image.new('RGB', (48, 36), 'yellow').save(edited)
        self.engine = GalleryEngine(self.root / 'index', self.models, self.database, self.roots)

        queries = []
        self.engine.visual.db.set_trace_callback(queries.append)
        try:
            resume_plan = self.engine.preview(verify=False)
            resume_gen = self.engine.build(resume_plan['plan_id'], lambda: False)
            step1 = next(resume_gen)
            # First step immediately encodes the 4 unindexed pictures instead of waiting
            # behind all 8 previously indexed ones.
            self.assertEqual(step1['visual_indexed'], 12)
            self.assertGreaterEqual(step1['visual_checked'], 4)
            remaining = list(resume_gen)
        finally:
            self.engine.visual.db.set_trace_callback(None)

        self.assertTrue(remaining)
        select_scans = [
            sql for sql in queries
            if 'SELECT' in sql and 'pool_documents' in sql
        ]
        self.assertEqual(len(select_scans), 1)
        status = self.engine.status()
        self.assertTrue(status['complete'])
        self.assertEqual(status['visual_indexed'], 12)
        # External disk edit to 1.png was still caught during the verification phase.
        self.assertIn('1', {hit['id'] for hit in self.search('visual')})


if __name__=='__main__':unittest.main()
