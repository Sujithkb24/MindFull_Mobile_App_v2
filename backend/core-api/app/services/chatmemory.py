import logging
from datetime import timedelta

from google.cloud import firestore

from ..core.store import getd, listd, qry
from ..core.utils import now
from . import rag_client
from .appconfig import get_config

log = logging.getLogger('mindfull.chatmemory')
MAX_RETRIES = 3


async def memory_enabled(db, uid):
    cfg = await get_config(db)
    if not cfg['rag'].get('memoryEnabled', True):
        return False
    c = await getd(db, 'consents', uid) or {}
    return bool(c.get('scopes', {}).get('chatMemory'))


async def load_personal(db, uid, prof):
    mem = await getd(db, 'chat_memory', uid)
    pref = prof.get('preferences', {})
    return {'goals': prof.get('goals', []), 'contentTypes': pref.get('contentTypes', []), 'ageGroup': prof.get('ageGroup'),
            'memory': {k: mem.get(k) for k in ('summary', 'patterns', 'facts')} if mem else None}


async def forget(db, uid):
    await db.collection('chat_memory').document(uid).delete()
    for e in await listd(qry(db, 'chat_episodes', ('studentId', '==', uid))):
        await db.collection('chat_episodes').document(e['id']).delete()
    for s in await listd(qry(db, 'chat_sessions', ('studentId', '==', uid))):
        if s.get('episodeOpen'):
            await db.collection('chat_sessions').document(s['id']).update({'episodeOpen': firestore.DELETE_FIELD, 'episodeStart': firestore.DELETE_FIELD,
                                                                          'moodSamples': firestore.DELETE_FIELD, 'reflections': firestore.DELETE_FIELD})


async def recent_messages(db, sid, n):
    snaps = await db.collection(f'chat_sessions/{sid}/messages').order_by('createdAt', direction='DESCENDING').limit(n).get()
    return [x.to_dict() for x in reversed(snaps)]


async def post_response(db, uid, sid):
    try:
        s = await getd(db, 'chat_sessions', sid)
        if not s or not await memory_enabled(db, uid):
            return
        hist = [{'role': m['role'], 'text': m['text']} for m in await recent_messages(db, sid, 6)]
        r = await rag_client.reflect_turn(hist, s.get('language', 'en'))
        if not r:
            return
        t, upd = now(), {}
        if r.get('mood') and r.get('confidence', 0) >= 0.5:
            m = r['mood']
            upd['moodSamples'] = (s.get('moodSamples') or [])[-39:] + [{'v': m['valence'], 's': m.get('stress'), 'e': m.get('emotions', []), 'at': t}]
        if r.get('reflection'):
            upd['reflections'] = (s.get('reflections') or [])[-9:] + [r['reflection']]
        if upd:
            await db.collection('chat_sessions').document(sid).update(upd)
        if r.get('episodeEnded'):
            await finalize_episode(db, uid, sid)
    except Exception:
        log.exception('post_response failed')


async def finalize_episode(db, uid, sid):
    s = await getd(db, 'chat_sessions', sid)
    if not s or not s.get('episodeOpen'):
        return False
    ref = db.collection('chat_sessions').document(sid)
    start = s.get('episodeStart') or s['createdAt']
    msgs = [m for m in await recent_messages(db, sid, 60) if m['createdAt'] >= start]
    turns = []
    for i, m in enumerate(msgs):
        nxt = msgs[i + 1] if i + 1 < len(msgs) else None
        if m.get('answerType') == 'crisis' or (m['role'] == 'user' and nxt and nxt.get('answerType') == 'crisis') or 'crisis' in (m.get('flags') or []):
            continue
        turns.append({'role': m['role'], 'text': m['text']})
    closed = {'episodeOpen': False, 'moodSamples': [], 'reflections': [], 'episodeFailures': 0, 'updatedAt': now()}
    if len(turns) < 2 or not await memory_enabled(db, uid):
        await ref.update(closed)
        return False
    cfg = await get_config(db)
    mem = await getd(db, 'chat_memory', uid) or {}
    recent = sorted(await listd(qry(db, 'chat_episodes', ('studentId', '==', uid))), key=lambda e: e['endedAt'])[-5:]
    res = await rag_client.reflect_episode(turns, s.get('moodSamples', []), s.get('reflections', []), mem,
                                           [{'summary': e['summary'], 'topics': e['topics'], 'moodAvg': e.get('moodAvg'), 'helpful': e.get('helpful', [])} for e in recent],
                                           s.get('language', 'en'))
    if not res:
        fails = s.get('episodeFailures', 0) + 1
        await ref.update(closed if fails >= MAX_RETRIES else {'episodeFailures': fails})
        return False
    t, ep = now(), res['episode']
    await db.collection('chat_episodes').add({'studentId': uid, 'sessionId': sid, 'startedAt': start, 'endedAt': t, 'summary': ep['summary'], 'topics': ep['topics'],
                                              'struggles': ep.get('struggles', []), 'helpful': ep.get('helpful', []), 'moodAvg': ep.get('moodAvg'), 'turnCount': len(turns),
                                              'createdAt': t, 'expiresAt': t + timedelta(days=cfg['retentionDays'].get('chatEpisodes', 365))})
    await db.collection('chat_memory').document(uid).set({**res['memory'], 'studentId': uid, 'patterns': res['patterns'], 'updatedAt': t})
    await ref.update({**closed, 'episodeStart': firestore.DELETE_FIELD})
    return True


async def finalize_idle(db, idle_minutes=30):
    cut, n = now() - timedelta(minutes=idle_minutes), 0
    for s in await listd(qry(db, 'chat_sessions', ('episodeOpen', '==', True))):
        if s['lastMessageAt'] < cut and await finalize_episode(db, s['studentId'], s['id']):
            n += 1
    return n
