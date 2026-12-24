"""JSONL local worker; one model owner and resumable, low-priority build steps."""
import importlib.metadata
from contextlib import redirect_stdout
import json
import os
import queue
from engine import failure_code
import sys
import threading
import time
import uuid

from tag_search import TagEngine, TagSources, SearchOptions
from pool import VectorPool
from models import Models
from documents import TextEngine, WikiSources, BlockSources
from gallery import GalleryEngine

write_lock = threading.Lock()
protocol_stdout = sys.stdout
IDLE_UNLOAD_SECONDS = 120
CHECKPOINT_QUIET_SECONDS = 120
CHECKPOINT_MAX_CHANGES = 32768
SEARCH_OPERATIONS = {'rp_recall', 'search', 'text_search', 'gallery_search'}


def emit(value):
    with write_lock:
        protocol_stdout.write(json.dumps(value, ensure_ascii=False, allow_nan=False) + '\n')
        protocol_stdout.flush()


class Worker:
    def __init__(self):
        self.queue = queue.PriorityQueue()
        self.sequence = 0; self.tokens = {}; self.jobs = {}
        self.engine = None; self.models = None; self.engines = {}; self.settings = None; self.pool = None
        self.last_use = time.monotonic(); self.running = True; self.suspended = False
        self.checkpoint_due = None

    def enqueue(self, value, priority=0):
        self.sequence += 1
        self.queue.put((priority, self.sequence, value))

    def _event(self, **values):
        emit({'event': 'index', **values})

    def _has_active_builds(self):
        return not self.suspended and any(not job['paused'] for job in self.jobs.values())

    def _settle_pool(self, *, force=False):
        active = self._has_active_builds()
        if self.pool and (force or not active):
            self.pool.checkpoint(remap=not active)
            self.checkpoint_due = None

    def _defer_checkpoint(self, job):
        if self.pool and self.pool.unsaved():
            self.checkpoint_due = time.monotonic() + CHECKPOINT_QUIET_SECONDS, job['id']

    def _checkpoint_in(self):
        if self.checkpoint_due is None or self._has_active_builds():
            return None
        return max(0, self.checkpoint_due[0] - time.monotonic())

    def _save_due_checkpoint(self):
        _, job_id = self.checkpoint_due
        self.checkpoint_due = None
        try:
            self._settle_pool()
        except Exception as error:
            # SQLite still holds the changes. Retry on the next update or
            # explicit save, without spinning if disk publication failed.
            try: status = self.engines['gallery'].status()
            except Exception: status = {}
            self._event(source='gallery', job_id=job_id, phase='error',
                        code=self.error_code(error), **status)

    def _step(self, job_id):
        job = self.jobs.get(job_id)
        if job is None or job['paused'] or self.suspended: return
        engine = self.engines[job['source']]
        gallery = job['source'] == 'gallery'
        deferred = gallery and not job.get('verify')
        try:
            progress = next(job['generator'])
            if gallery and self.pool and self.pool.pending_changes() >= CHECKPOINT_MAX_CHANGES:
                self._settle_pool(force=True)
            self._event(source=job['source'],job_id=job_id, phase='building' if progress.get('building') else 'checking', **progress)
            self.enqueue({'_step':job_id}, 10)
        except StopIteration:
            self.jobs.pop(job_id, None)
            try:
                if deferred and not job['cancel'].is_set():
                    self._defer_checkpoint(job)
                else:
                    self._settle_pool()
            except Exception as error:
                status = engine.status()
                if job['source'] == 'tags' and status['complete'] and status.get('upgrade_failed'):
                    self._event(source='tags',job_id=job_id,phase='complete',**status)
                else:
                    code = self.error_code(error)
                    engine.set_build_error(code)
                    self._event(source=job['source'],job_id=job_id,phase='error',code=code,**engine.status())
                return
            status = engine.status()
            phase = ('paused' if job['cancel'].is_set() else 'error' if status.get('error')
                     else 'pending' if status.get('sync_pending') else 'complete')
            self._event(source=job['source'], job_id=job_id, phase=phase, **status)
        except Exception as error:
            self.jobs.pop(job_id, None)
            job['generator'].close()
            if gallery:
                self._defer_checkpoint(job)
            code = self.error_code(error)
            engine.set_build_error(code)
            if code == 'source_changed':
                self._event(source=job['source'], job_id=job_id, phase='pending', **engine.status())
            else:
                self._event(source=job['source'],job_id=job_id, phase='error', code=code, **engine.status())
        finally:
            self.last_use = time.monotonic()

    @staticmethod
    def _source_signature(engine, job):
        if isinstance(engine, GalleryEngine):
            return engine.signature(job['channels'])
        return engine.sources.signature()

    error_code = staticmethod(failure_code)

    def close(self):
        # Release every owner even if one cleanup fails. Shared Engine.close()
        # only closes its scoped connection; the pool publishes one checkpoint.
        jobs, engines, pool, models = self.jobs, self.engines, self.pool, self.models
        self.jobs = {}; self.engines = {}; self.engine = self.pool = self.models = None
        self.checkpoint_due = None
        error = None
        def attempt(action):
            nonlocal error
            try: action()
            except Exception as failure:
                if error is None: error = failure
        for job in jobs.values():
            job['cancel'].set(); attempt(job['generator'].close)
        for engine in engines.values(): attempt(engine.close)
        if pool: attempt(pool.close)
        if models: attempt(models.unload)
        if error is not None: raise error

    def execute(self, op, p, token, progress=None):
        if op == 'configure':
            if token.is_set(): raise ValueError('cancelled')
            if progress: progress('opening', 0, 0)
            self.close()
            models = Models(p['embedding'], p.get('device','auto'))
            self.models = models
            enabled = p.get('sources',['tags'])
            if not isinstance(enabled,list) or any(s not in ('tags','wiki','blocks','gallery') for s in enabled): raise ValueError('invalid_source')
            root = os.path.abspath(p['directory'])
            self.pool = VectorPool(root,models.fingerprint,progress=progress,cancelled=token.is_set)
            if progress: progress('sources', 0, 0)
            if 'tags' in enabled:
                self.engine = self.engines['tags'] = TagEngine(os.path.join(root,'danbooru-search-v1'),models,TagSources(p.get('tag_corpus'),catalog=p.get('catalog',''),runtime=p.get('runtime',''),wiki=p.get('wiki',''),semantics=p.get('tag_semantics',''),supplements=p.get('tag_supplements','')),pool=self.pool)
            if 'wiki' in enabled:
                self.engines['wiki'] = TextEngine(os.path.join(root,'wiki-v1'),models,WikiSources(p['wiki'],p['catalog'],p.get('translations','')),pool=self.pool,collection='wiki')
            if 'blocks' in enabled:
                self.engines['blocks'] = TextEngine(os.path.join(root,'blocks-v1'),models,BlockSources(p['blocks']),pool=self.pool,collection='blocks')
            if 'gallery' in enabled:
                self.engines['gallery'] = GalleryEngine(os.path.join(root,'gallery-v1'),models,p['runtime'],p['gallery_roots'],pool=self.pool)
            self.settings = p; self.suspended = False
            if token.is_set(): raise ValueError('cancelled')
            return self.status(progress=progress, cancelled=token.is_set)
        if self.models is None: raise ValueError('not_configured')
        if op == 'status':
            return {**self.status(), **self.models.status()}
        if op in ('suspend','unload'):
            self.suspended = op == 'suspend'
            self.models.unload()
            self._settle_pool()
            return {**self.status(),'suspended':self.suspended}
        if op == 'release':
            self.suspended = False
            for job_id,j in self.jobs.items():
                if not j['paused']: self.enqueue({'_step':job_id},10)
            return {'suspended':False}
        if op == 'rp_recall':
            # Request-local corpus only. No writes to any persistent index.
            if self.suspended:
                return {'matches': [], 'fallback': 'resource_busy'}
            rows = p.get('texts')
            query = p.get('query')
            if (not isinstance(query, str) or not query.strip() or
                    not isinstance(rows, list) or len(rows) > 96 or
                    any(not isinstance(row, str) or len(row) > 640 for row in rows)):
                raise ValueError('invalid_recall')
            if not rows:
                return {'matches': []}
            self.last_use = time.monotonic()
            if token.is_set():
                raise ValueError('cancelled')
            needle = self.models.embed([query[:320]], query=True)[0]
            ranked = []
            for offset in range(0, len(rows), 8):
                if token.is_set():
                    raise ValueError('cancelled')
                scores = self.models.embed(rows[offset:offset + 8]) @ needle
                ranked.extend((float(score), offset + i) for i, score in enumerate(scores))
            return {'matches': [i for _, i in sorted(ranked, reverse=True)[:6]]}
        source = p.get('source','tags')
        if source not in ('tags','wiki','blocks','gallery'): raise ValueError('invalid_source')
        engine = self.engines.get(source)
        if engine is None: raise ValueError('disabled_source')
        if op == 'preview':
            if source == 'gallery':
                return engine.preview(verify=(p['verify'] is True) if 'verify' in p else None,
                                      automatic=p.get('automatic') is True)
            return engine.preview()
        if op == 'start':
            # Validate before clearing, in this same serialized command.
            if p.get('automatic'):
                status = engine.status()
                if source == 'gallery' and engine.plan:
                    if not set(engine.plan['channels']) <= set(status['eligible_channels']):
                        raise ValueError('invalid_plan')
                if (self.suspended or p.get('rebuild') or not status['auto_update_allowed'] or
                        (status['complete'] and not status.get('upgrade_pending'))):
                    raise ValueError('invalid_plan')
            engine.validate_plan(p['plan_id'])
            if p.get('rebuild'):
                if any(j['source']==source and not j['paused'] for j in self.jobs.values()): raise ValueError('index_busy')
                for previous,job in list(self.jobs.items()):
                    if job['source']==source:
                        job['cancel'].set();job['generator'].close();self.jobs.pop(previous)
                engine.clear()
                # A destructive rebuild cannot reuse an incremental plan.
                engine.plan.pop('incremental_names', None)
            elif any(j['source']==source for j in self.jobs.values()): raise ValueError('index_busy')
            job_id = uuid.uuid4().hex
            cancellation = threading.Event()
            generator = engine.build(p['plan_id'], cancellation.is_set,
                progress=lambda value: self._event(source=source,job_id=job_id,phase='building',**value))
            # Validate the plan before acknowledging start; first work is queued.
            if not engine.plan or engine.plan['plan_id'] != p['plan_id']:
                raise ValueError('invalid_plan')
            # Persist the confirmed scope before the first queued step. A
            # changing source between start and step must not lose consent.
            engine.confirm()
            self.jobs[job_id] = {'id':job_id,'source':source,'generator':generator,'cancel':cancellation,'paused':False,
                                 'signature':engine.plan['source_signature'],
                                 'channels':engine.plan.get('channels'),
                                 'verify':bool(p.get('rebuild') or engine.plan.get('verify'))}
            self.enqueue({'_step':job_id},10)
            return {'job_id':job_id}
        if op in ('pause','resume'):
            job = self.jobs.get(p['job_id'])
            if op == 'resume' and job is None: raise ValueError('job_missing')
            if job and job['source'] != source: raise ValueError('invalid_source')
            if job and job['source'] == source:
                if op == 'resume' and job['signature'] != self._source_signature(engine, job):
                    job['cancel'].set();job['generator'].close()
                    plan = (engine.preview(verify=job.get('verify'), channels=job['channels'])
                            if source == 'gallery' else engine.preview())
                    cancellation = threading.Event()
                    job.update(generator=engine.build(plan['plan_id'],cancellation.is_set,
                        progress=lambda value: self._event(source=source,job_id=p['job_id'],phase='building',**value)),cancel=cancellation,
                               signature=engine.plan['source_signature'])
                job['paused'] = op == 'pause'
                if op == 'resume': self.enqueue({'_step':p['job_id']},10)
            engine.set_paused(op == 'pause')
            if op == 'pause': self._settle_pool(force=source == 'gallery')
            return {'job_id':p['job_id'],'paused':op == 'pause',**engine.status()}
        if op == 'clear':
            for job_id,job in list(self.jobs.items()):
                if job['source'] == source:
                    job['cancel'].set(); job['generator'].close(); self.jobs.pop(job_id)
            engine.clear()
            return engine.status()
        if op == 'text_search':
            if source not in ('wiki','blocks'): raise ValueError('invalid_source')
            if self.suspended: return {'items':[],'fallback':'resource_busy'}
            self.last_use = time.monotonic()
            allowed = p.get('allowed'); categories = p.get('categories')
            if allowed is not None and (not isinstance(allowed,list) or len(allowed)>100000): raise ValueError('source_too_large')
            if categories is not None and (not isinstance(categories,list) or len(categories)>32): raise ValueError('invalid_source')
            return engine.search_text(p['query'][:32768],allowed,categories,
                min(80,max(1,p.get('limit',40))),token.is_set)
        if op == 'gallery_search':
            if source != 'gallery': raise ValueError('invalid_source')
            if self.suspended: return {'items':[],'fallback':'resource_busy'}
            self.last_use = time.monotonic()
            scope = p.get('scope')
            if not isinstance(scope,str) or os.path.getsize(scope)>64*1024*1024: raise ValueError('source_too_large')
            with open(scope,encoding='utf-8') as stream: paths = json.load(stream)
            if not isinstance(paths,list) or len(paths)>500000 or any(not isinstance(path,str) for path in paths): raise ValueError('source_too_large')
            return engine.search(p.get('query',''),paths,p.get('image',''),p.get('mode','mixed'),
                min(80,max(1,p.get('limit',60))),token.is_set)
        if op == 'search':
            if source != 'tags': raise ValueError('invalid_source')
            if self.suspended: return {'items':[],'fallback':'resource_busy'}
            query = p['query']
            if not isinstance(query,str): raise ValueError('invalid_source')
            self.last_use = time.monotonic()
            return engine.search(query,p.get('existing',[])[:20000],
                min(80,max(1,p.get('limit',40))),token.is_set,SearchOptions.parse(p))
        raise ValueError('unknown_operation')

    def status(self, progress=None, cancelled=lambda: False):
        sources = {}
        for name,engine in self.engines.items():
            if cancelled(): raise ValueError('cancelled')
            if progress: progress('sources', len(sources), len(self.engines))
            status = engine.status()
            jobs = [j for j in self.jobs.values() if j['source'] == name]
            paused = status['paused'] or bool(jobs and all(j['paused'] for j in jobs))
            running = bool(jobs and not paused and not self.suspended)
            sources[name] = {**status,'paused':paused,
                'error':None if running else status.get('error'),
                'building':running and status['building'],
                'checking':running and not status['building']}
        tags = sources.get('tags',{'indexed':0,'total':0,'bytes':0,'complete':False,'partial':False,'building':False,'paused':False})
        return {**tags,'sources':sources,'suspended':self.suspended,
                'jobs':[{k:v for k,v in j.items() if k in ('id','paused','source')} for j in self.jobs.values()]}

    def _unload_in(self):
        if (self.models is None or
                self.models.encoder is None or
                self._has_active_builds()):
            return None
        return max(0, self.last_use + IDLE_UNLOAD_SECONDS - time.monotonic())

    def run(self):
        try:
            self._run()
        finally:
            try: self.close()
            except Exception:
                emit({'event':'shutdown','phase':'failed'})
                raise
            finally:
                if self.running:
                    # The transport can remain alive after its executor dies.
                    # Publish only after owners have finished their checkpoint.
                    emit({'event':'fatal','code':'worker_failed'})
            if not self.running: emit({'event':'shutdown','phase':'complete'})

    def _run(self):
        while self.running:
            checkpoint_in = self._checkpoint_in()
            if checkpoint_in == 0:
                self._save_due_checkpoint()
            unload_in = self._unload_in()
            if unload_in == 0:
                self.models.unload()
                unload_in = None
            timeout = min((due for due in (unload_in, self._checkpoint_in())
                           if due is not None), default=None)
            try: _,_,request = self.queue.get(timeout=timeout)
            except queue.Empty: continue
            if request is None: continue
            if '_step' in request:
                self._step(request['_step']); continue
            request_id = request['id']; token = self.tokens.get(request_id,threading.Event())
            try:
                if token.is_set(): raise ValueError('cancelled')
                if request['op'] in SEARCH_OPERATIONS:
                    emit({'event': 'search_start', 'request_id': request_id})
                def progress(phase, processed, total):
                    emit({'event':'initialization','request_id':request_id,
                          'phase':phase,'processed':processed,'total':total})
                result = self.execute(request['op'],request.get('params',{}),token,progress)
                if token.is_set(): raise ValueError('cancelled')
                emit({'id':request_id,'result':result})
            except Exception as error:
                emit({'id':request_id,'error':{'code':self.error_code(error)}})
            finally: self.tokens.pop(request_id,None)
    def main(self):
        # Libraries may print progress to stdout. Keep the strict JSON pipe
        # isolated, including imports and prints from the inference thread.
        with redirect_stdout(sys.stderr):
            self._main()

    def _main(self):
        # Load native runtimes on the main thread before it blocks reading stdin.
        # On Windows, first importing NumPy/OpenBLAS from the executor thread
        # while the CRT is reading a pipe can deadlock inside DLL initialization.
        import numpy
        import torch
        torch.set_num_threads(3)
        import sentence_transformers
        import usearch.index
        thread = threading.Thread(target=self.run,daemon=True); thread.start()
        emit({'event':'ready','protocol':1,'search_start':True,'versions':{name:importlib.metadata.version(name)
             for name in ('torch','transformers','sentence-transformers','numpy','usearch')}})
        for line in sys.stdin:
            if len(line) > 4*1024*1024: continue
            try:
                request = json.loads(line)
                if request.get('op') == 'shutdown': break
                if request.get('op') == 'cancel':
                    token = self.tokens.get(request.get('target'))
                    if token: token.set()
                    continue
                if not isinstance(request.get('id'),int) or len(self.tokens) >= 64: continue
                self.tokens[request['id']] = threading.Event()
                self.enqueue(request, -1 if request['op'] in ('pause','suspend','configure') else 0)
            except (ValueError,KeyError,TypeError): continue
        self.running = False
        for token in self.tokens.values(): token.set()
        for job in list(self.jobs.values()): job['cancel'].set()
        self.enqueue(None, -2)  # Wake an executor waiting without a deadline.
        # The owning client bounds graceful shutdown and can terminate its Job.
        # Do not abandon a daemon writer halfway through a large checkpoint.
        thread.join()


if __name__ == '__main__':
    # Library progress belongs on stderr, never on the JSON protocol stream.
    Worker().main()
