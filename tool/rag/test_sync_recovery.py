"""Production worker scheduling and scoped checkpoint recovery on isolated stores."""
import os
import threading
import unittest
from unittest.mock import patch

import test_gallery as photos
import test_tag_search as tags
from gallery import GalleryEngine
from tag_search import TagEngine, TagSources
from worker import Worker


class SyncCase(unittest.TestCase):
    def connect(self):
        self.worker = Worker()
        self.worker.engines = {self.source: self.engine}
        self.worker.models = self.models
        self.events = []
        self.worker._event = lambda **event: self.events.append(event)

    def status(self):
        return self.worker.status()['sources'][self.source]

    def start(self, automatic=False):
        token = threading.Event()
        request = dict(source=self.source, automatic=automatic, verify=not automatic)
        plan = self.worker.execute('preview', request, token)
        return self.worker.execute('start', dict(request, plan_id=plan['plan_id']), token)['job_id']

    def finish(self, job):
        for _ in range(40):
            if job not in self.worker.jobs:
                return self.events[-1]['phase']
            self.worker._step(job)
        self.fail('worker did not finish')


class TagRecovery(SyncCase):
    source = 'tags'
    tearDown = tags.TagSearchTests.tearDown

    def setUp(self):
        tags.TagSearchTests.setUp(self)
        self.connect()

    def reopen(self):
        self.engine.close()
        self.engine = TagEngine(self.root/'index', self.models, TagSources(self.corpus))
        self.connect()

    def stored(self):
        return self.engine.db.execute('SELECT id,name,digest,vector FROM documents ORDER BY id').fetchall()

    def legacy(self):
        with self.engine.db:
            self.engine.db.execute("INSERT OR REPLACE INTO metadata VALUES('build_error','source_changed')")
        self.reopen()

    def test_legacy_sticky_error_recovers_after_quiet_time_without_rewriting_vectors(self):
        self.finish(self.start())
        before = self.stored()
        self.models.embedded.clear()
        with patch('engine.time.monotonic', return_value=10) as clock:
            self.legacy()
            status = self.status()
            self.assertIsNone(status['error'])
            self.assertTrue(status['sync_pending'])
            self.assertFalse(status['auto_update_allowed'])
            self.assertFalse(self.engine.db.execute("SELECT 1 FROM metadata WHERE key='build_error'").fetchone())
            clock.return_value = 21
            self.assertTrue(self.status()['auto_update_allowed'])
            self.assertEqual(self.finish(self.start(True)), 'complete')
            self.reopen()
            self.assertTrue(self.status()['complete'])
            self.assertFalse(self.status()['sync_pending'])
        self.assertEqual(before, self.stored())
        self.assertEqual(self.models.embedded, [])

    def test_no_implicit_consent_or_resume(self):
        for paused in (False, True):
            if paused:
                self.finish(self.start())
                self.engine.set_paused(True)
            self.legacy()
            self.assertFalse(self.status()['sync_pending'])
            with patch('engine.time.monotonic', return_value=1e10):
                self.assertFalse(self.status()['auto_update_allowed'])
                with self.assertRaisesRegex(ValueError, 'invalid_plan'):
                    self.start(True)
            self.assertEqual(self.status()['paused'], paused)

    def test_live_change_is_pending_and_stability_timer_restarts(self):
        with patch('engine.time.monotonic', return_value=10) as clock:
            job = self.start()
            self.worker._step(job)
            before = self.stored()
            self.records[-1]['wiki'] += ' new'
            tags.write_corpus(self.corpus, self.records)
            self.assertEqual(self.finish(job), 'pending')
            self.assertTrue(self.status()['partial'])
            self.assertIsNone(self.status()['error'])
            self.assertFalse(self.status()['auto_update_allowed'])
            clock.return_value = 19
            self.records[-1]['wiki'] += ' again'
            tags.write_corpus(self.corpus, self.records)
            self.status()
            clock.return_value = 21
            self.assertFalse(self.status()['auto_update_allowed'])
            clock.return_value = 35
            self.assertEqual(self.finish(self.start(True)), 'complete')
            self.assertEqual(before, self.stored()[:32])
            self.assertEqual(len(self.models.embedded), 96)

    def test_plan_accepted_then_source_changes_before_first_step(self):
        job = self.start()
        self.records[-1]['wiki'] += ' modified'
        tags.write_corpus(self.corpus, self.records)
        self.assertEqual(self.finish(job), 'pending')
        self.assertEqual(self.status()['indexed'], 0)
        self.assertTrue(self.status()['sync_pending'])

    def test_identical_worker_copy_and_timestamp_change_preserve_checkpoint(self):
        self.finish(self.start())
        before = self.stored()
        self.corpus = self.root/'new-worker.csv'
        self.corpus.write_bytes(self.engine.sources.path.read_bytes())
        os.utime(self.corpus, (1000000000,1000000000))
        self.reopen()
        self.assertTrue(self.status()['complete'])
        self.records[3]['wiki'] = 'a changed definition'
        tags.write_corpus(self.corpus, self.records)
        self.assertFalse(self.status()['complete'])
        self.models.embedded.clear()
        self.assertEqual(self.finish(self.start(True)), 'complete')
        self.assertEqual(self.models.embedded, ['a changed definition'])
        self.assertEqual(sum(a != b for a,b in zip(before,self.stored())), 1)

    def test_deletion_and_addition_same_count_reconcile_by_identity(self):
        self.finish(self.start())
        self.records[1]['name'] = 'new_tag'
        tags.write_corpus(self.corpus, self.records)
        self.assertTrue(self.status()['sync_pending'])
        self.assertEqual(self.finish(self.start(True)), 'complete')
        stored = {row[1] for row in self.stored()}
        self.assertEqual(len(stored), 96)
        self.assertFalse(any('blue_eyes' in row for row in stored))
        self.assertEqual(sum('new_tag' in row for row in stored), 4)


class GalleryRecovery(SyncCase):
    source = 'gallery'
    tearDown = photos.GalleryTests.tearDown
    change = photos.GalleryTests.change
    add_images = photos.GalleryTests._add_images

    def setUp(self):
        photos.GalleryTests.setUp(self)
        self.change('UPDATE gallery_images SET is_deleted=1 WHERE id=4')
        self.add_images(10, 9)
        self.connect()

    def test_drift_only_replans_changed_channel(self):
        job = self.start()
        self.worker._step(job)
        self.add_images(30, 1)
        self.assertEqual(self.finish(job), 'pending')
        channels = self.status()['channels']
        self.assertTrue(channels['visual']['sync_pending'])
        self.assertTrue(channels['parameters']['complete'])
        self.assertFalse(self.status()['auto_update_allowed'])
        self.assertTrue(self.engine.search('beach',None,'','parameters',5,lambda:False)['items'])
        with patch('engine.time.monotonic', return_value=1e10):
            self.assertEqual(self.status()['eligible_channels'], ['visual'])
            with patch.object(self.engine.text,'build_pictures',side_effect=AssertionError('wrong channel')):
                self.assertEqual(self.finish(self.start(True)), 'complete')
        self.assertEqual(self.models.images,13)
        self.assertEqual(self.status()['visual_indexed'],13)

    def test_hard_failure_is_scoped_and_other_channel_can_continue(self):
        with patch.object(self.models,'embed_images',side_effect=RuntimeError('invalid_embeddings')):
            self.assertEqual(self.finish(self.start()), 'error')
        self.assertTrue(self.status()['channels']['parameters']['complete'])
        self.assertEqual(self.status()['channels']['visual']['error'], 'invalid_embeddings')
        self.assertFalse(self.status()['auto_update_allowed'])
        self.change("UPDATE gallery_metadata SET positive_prompt_text='new body' WHERE image_id=1")
        self.assertEqual(self.status()['eligible_channels'], ['parameters'])
        with patch.object(self.engine.visual,'build_pictures',side_effect=AssertionError('retried failure')):
            self.assertEqual(self.finish(self.start(True)), 'error')
        self.assertTrue(self.status()['channels']['parameters']['complete'])
        self.assertEqual(self.status()['error'], 'invalid_embeddings')
        self.assertEqual(self.finish(self.start()), 'complete')
        self.assertIsNone(self.status()['error'])

    def test_unreadable_channel_cannot_break_healthy_channel_or_status(self):
        self.finish(self.start())
        self.change("UPDATE gallery_metadata SET positive_prompt_text='new body' WHERE image_id=1")
        with patch.object(self.engine.visual.sources, 'snapshot', side_effect=PermissionError('private')):
            self.assertEqual(self.status()['channels']['visual']['error'], 'source_unavailable')
            self.assertIsNone(self.status()['source_error'])
            self.assertEqual(self.status()['eligible_channels'], ['parameters'])
            job = self.start(True)
            self.worker._step(job)
            args = dict(source='gallery', job_id=job)
            self.worker.execute('pause', args, threading.Event())
            self.change("UPDATE gallery_metadata SET positive_prompt_text='later' WHERE image_id=1")
            self.worker.execute('resume', args, threading.Event())
            self.assertEqual(self.finish(job), 'error')
            self.assertTrue(self.status()['channels']['parameters']['complete'])
        self.assertTrue(self.status()['complete'])
        self.assertIsNone(self.status()['error'])

    def test_legacy_dual_errors_reopen_pause_and_resume(self):
        self.finish(self.start())
        for engine in (self.engine.visual,self.engine.text):
            with engine.db:
                engine.db.execute("INSERT INTO metadata VALUES('build_error','source_changed')")
        self.engine.close()
        self.engine = GalleryEngine(self.root/'index', self.models, self.database, self.roots)
        self.connect()
        self.assertIsNone(self.status()['error'])
        self.assertTrue(self.status()['sync_pending'])
        with patch('engine.time.monotonic', return_value=1e10):
            self.assertEqual(len(self.status()['eligible_channels']),2)
            self.engine.set_paused(True)
            self.assertFalse(self.status()['auto_update_allowed'])
            self.engine.set_paused(False)
            self.assertEqual(self.finish(self.start(True)), 'complete')
        self.assertEqual(self.models.images,12)
