import asyncio
import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import Depends, FastAPI, Header, HTTPException

from . import llm, memory, pipeline, store, websearch
from .config import settings
from .embed import get_embedder
from .evaluation import evaluate
from .index import build
from .ingestion import ingest_file

log = logging.getLogger('rag')
logging.basicConfig(level=logging.INFO)


def auth(x_internal_token: str | None = Header(None)):
    if x_internal_token != settings.rag_token:
        raise HTTPException(403, 'forbidden')


async def poll():
    while True:
        try:
            await asyncio.to_thread(store.load_active)
        except Exception as e:
            log.warning('index poll failed: %s', e)
        await asyncio.sleep(60)


@asynccontextmanager
async def lifespan(app):
    try:
        await asyncio.to_thread(store.load_active)
    except Exception as e:
        log.warning('no active index: %s', e)
    t = asyncio.create_task(poll())
    yield
    t.cancel()


app = FastAPI(title='MindFull RAG Service', version='1.1.0', lifespan=lifespan)


@app.get('/health')
def health():
    return {'status': 'ok'}


@app.get('/ready')
def ready():
    ix = store.STATE['index']
    return {'ready': ix is not None, 'indexVersion': ix.version if ix else None, 'llm': llm.enabled(), 'llmProvider': settings.llm_provider, 'llmModel': llm.model(), 'webSearch': websearch.enabled()}


@app.post('/internal/rag/query', dependencies=[Depends(auth)])
def query(body: dict):
    return pipeline.answer(store.STATE['index'], body)


@app.post('/internal/rag/ingest', dependencies=[Depends(auth)])
def ingest(body: dict):
    ref = store.fs().collection('kb_documents').document(body['docId'])
    snap = ref.get()
    if not snap.exists:
        raise HTTPException(404, 'doc_not_found')
    d = snap.to_dict()
    ref.update({'status': 'processing', 'updatedAt': store.now()})
    try:
        chunks = ingest_file(Path(settings.data_dir) / d['storagePath'], {**d, 'docId': body['docId']})
    except Exception as e:
        ref.update({'status': 'failed', 'error': str(e), 'updatedAt': store.now()})
        raise HTTPException(422, str(e))
    col = store.fs().collection('kb_chunks')
    for old in col.where('docId', '==', body['docId']).stream():
        old.reference.delete()
    for c in chunks:
        col.document(c['chunkId']).set({**c, 'active': True, 'indexVersion': None, 'createdAt': store.now()})
    ref.update({'status': 'indexed', 'chunkCount': len(chunks), 'error': None, 'updatedAt': store.now()})
    return {'docId': body['docId'], 'chunks': len(chunks)}


@app.post('/internal/rag/reindex', dependencies=[Depends(auth)])
def reindex(body: dict | None = None):
    docs = {s.id for s in store.fs().collection('kb_documents').where('active', '==', True).stream()}
    chunks = [s.to_dict() for s in store.fs().collection('kb_chunks').where('active', '==', True).stream()]
    chunks = sorted([c for c in chunks if c['docId'] in docs], key=lambda c: (c['docId'], c['position']))
    keep = ('chunkId', 'docId', 'docTitle', 'topic', 'language', 'section', 'page', 'position', 'text', 'tokenCount', 'contentHash')
    chunks = [{k: c[k] for k in keep if k in c} for c in chunks]
    if not chunks:
        raise HTTPException(409, 'no_chunks')
    version = store.next_version()
    ix = build(chunks, get_embedder(settings.embed_model), version)
    ix.save(store.idx_dir() / version)
    metrics = evaluate(ix, settings.golden_path)
    store.fs().collection('kb_index_versions').document(version).set({
        'version': version, 'status': 'ready', 'storagePrefix': f'indexes/{version}/', 'embeddingModel': ix.meta['embeddingModel'],
        'embeddingDim': ix.meta['embeddingDim'], 'docCount': ix.meta['docCount'], 'chunkCount': ix.meta['chunkCount'],
        'metrics': metrics.get('overall', {}), 'metricsByLanguage': metrics, 'builtAt': store.now(), 'createdBy': 'operator'})
    return {'version': version, 'chunks': ix.meta['chunkCount'], 'metrics': metrics}


@app.post('/internal/rag/activate', dependencies=[Depends(auth)])
def activate(body: dict):
    v = body['version']
    if not (store.idx_dir() / v).exists():
        raise HTTPException(404, 'version_not_found')
    store.load(v)
    store.set_pointer(v)
    try:
        store.activate_in_firestore(v)
    except Exception as e:
        log.warning('firestore status not updated: %s', e)
    return {'active': v}


@app.post('/internal/rag/eval', dependencies=[Depends(auth)])
def run_eval(body: dict | None = None):
    return evaluate(store.STATE['index'], settings.golden_path)


@app.post('/internal/rag/reflect/turn', dependencies=[Depends(auth)])
def reflect_turn(body: dict):
    return memory.analyze_turn(body.get('history') or [], body.get('language', 'en'))


@app.post('/internal/rag/reflect/episode', dependencies=[Depends(auth)])
def reflect_episode(body: dict):
    return memory.reflect_episode(body.get('turns') or [], body.get('moodSamples') or [], body.get('reflections') or [], body.get('memory') or {},
                                  body.get('recentEpisodes') or [], body.get('language', 'en'))
