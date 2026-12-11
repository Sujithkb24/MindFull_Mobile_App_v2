import json
import logging
import threading
from datetime import datetime, timezone
from pathlib import Path

from .config import settings
from .index import Index

log = logging.getLogger('rag.store')
STATE = {'index': None, 'lock': threading.Lock()}
_fs = None


def idx_dir():
    return Path(settings.data_dir) / 'indexes'


def fs():
    global _fs
    if _fs is None:
        from google.cloud import firestore
        _fs = firestore.Client(project=settings.firebase_project_id)
    return _fs


def now():
    return datetime.now(timezone.utc)


def active_version():
    if settings.use_firestore:
        try:
            for s in fs().collection('kb_index_versions').where('status', '==', 'active').limit(1).stream():
                return s.id
        except Exception as e:
            log.warning('firestore unavailable: %s', e)
    p = idx_dir() / 'active.json'
    return json.loads(p.read_text())['version'] if p.exists() else None


def load(version):
    ix = Index.load(idx_dir() / version)
    with STATE['lock']:
        STATE['index'] = ix
    return ix


def load_active():
    v = active_version()
    cur = STATE['index']
    if v and (cur is None or cur.version != v) and (idx_dir() / v).exists():
        load(v)
    return STATE['index']


def set_pointer(version):
    idx_dir().mkdir(parents=True, exist_ok=True)
    (idx_dir() / 'active.json').write_text(json.dumps({'version': version}))


def next_version():
    nums = [int(p.name[1:]) for p in idx_dir().glob('v*') if p.name[1:].isdigit()] if idx_dir().exists() else []
    return f'v{(max(nums) + 1 if nums else 1):04d}'


def activate_in_firestore(version):
    if not settings.use_firestore:
        return
    col = fs().collection('kb_index_versions')
    for s in col.where('status', '==', 'active').stream():
        if s.id != version:
            s.reference.update({'status': 'retired'})
    col.document(version).set({'status': 'active', 'activatedAt': now()}, merge=True)
