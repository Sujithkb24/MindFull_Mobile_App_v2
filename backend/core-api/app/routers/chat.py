from datetime import timedelta

from fastapi import APIRouter, BackgroundTasks, Depends, Query

from ..core.deps import rate
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import page
from ..core.security import student
from ..core.store import getd, listd, qry
from ..core.utils import clean, now, ok
from ..schemas import ChatMsg, Feedback
from ..services import chatmemory, rag_client
from ..services.appconfig import get_config
from ..services.crisis import raise_crisis, support_prompt
from ..services.i18n import tr

router = APIRouter(tags=['chat'])
ST = Depends(student())


async def own(db, sid, uid):
    s = await getd(db, 'chat_sessions', sid)
    if not s or s['studentId'] != uid:
        raise AppError(404, 'not_found')
    return s


@router.post('/chat/sessions', status_code=201)
async def create(u=ST, db=Depends(get_db)):
    cfg = await get_config(db)
    t = now()
    ref = db.collection('chat_sessions').document()
    doc = {'studentId': u['uid'], 'title': 'New chat', 'status': 'active', 'language': u['locale'], 'messageCount': 0, 'lastMessageAt': t, 'topics': [],
           'hadCrisisFlag': False, 'createdAt': t, 'updatedAt': t, 'expiresAt': t + timedelta(days=cfg['retentionDays']['chatMessages'])}
    await ref.set(doc)
    return ok({**doc, 'id': ref.id})


@router.get('/chat/sessions')
async def sessions(limit: int = Query(20, ge=1, le=100), cursor: str | None = None, u=ST, db=Depends(get_db)):
    q = qry(db, 'chat_sessions', ('studentId', '==', u['uid'])).order_by('lastMessageAt', direction='DESCENDING')
    items, nxt = await page(db, q, 'chat_sessions', limit, cursor)
    return ok(items, nextCursor=nxt)


@router.get('/chat/sessions/{sid}/messages')
async def messages(sid: str, limit: int = Query(50, ge=1, le=100), cursor: str | None = None, u=ST, db=Depends(get_db)):
    await own(db, sid, u['uid'])
    items, nxt = await page(db, db.collection(f'chat_sessions/{sid}/messages').order_by('createdAt'), f'chat_sessions/{sid}/messages', limit, cursor)
    return ok(items, nextCursor=nxt)


@router.post('/chat/sessions/{sid}/messages', dependencies=[Depends(rate('chat', 20, 60))])
async def send(sid: str, bg: BackgroundTasks, body: ChatMsg, u=ST, db=Depends(get_db)):
    s = await own(db, sid, u['uid'])
    cfg = await get_config(db)
    text = clean(body.text)
    prof = await getd(db, 'student_profiles', u['uid']) or {}
    pref = prof.get('preferences', {}).get('chatLanguage', 'auto')
    prev = await db.collection(f'chat_sessions/{sid}/messages').order_by('createdAt', direction='DESCENDING').limit(6).get()
    hist = [{'role': x.to_dict()['role'], 'text': x.to_dict()['text'], 'answerType': x.to_dict().get('answerType')} for x in reversed(prev)]
    mem_on = await chatmemory.memory_enabled(db, u['uid'])
    personal = await chatmemory.load_personal(db, u['uid'], prof) if mem_on else None
    rcfg = {**cfg['rag'], 'webSearch': bool(cfg['rag'].get('webSearch')) and not prof.get('isMinor')}
    r = await rag_client.query(text, hist, pref, rcfg, cfg['helplines'], personal)
    lang = r.get('language', u['locale'])
    t = now()
    exp = t + timedelta(days=cfg['retentionDays']['chatMessages'])
    uref, bref = db.collection(f'chat_sessions/{sid}/messages').document(), db.collection(f'chat_sessions/{sid}/messages').document()
    crisis = r.get('answerType') == 'crisis' or 'crisis' in r.get('flags', [])
    prompt = {'show': False}
    if crisis:
        await raise_crisis(db, u['uid'], 'chatbot', {'sessionId': sid, 'intent': r.get('intent')}, 'critical')
        prompt = await support_prompt(db, 'critical', lang)
    first = s['messageCount'] == 0
    b = db.batch()
    b.set(uref, {'role': 'user', 'text': text, 'flags': [], 'createdAt': t, 'expiresAt': exp})
    b.set(bref, {'role': 'bot', 'text': r['text'], 'answerType': r.get('answerType'), 'sources': r.get('sources', []), 'confidence': r.get('confidence'),
                 'intent': r.get('intent'), 'flags': r.get('flags', []), 'indexVersion': r.get('indexVersion'), 'latencyMs': r.get('latencyMs'),
                 'createdAt': t + timedelta(milliseconds=1), 'expiresAt': exp})
    topics = list(dict.fromkeys(s.get('topics', []) + r.get('topics', [])))[:10]
    upd = {'messageCount': s['messageCount'] + 2, 'lastMessageAt': t, 'topics': topics, 'language': lang, 'updatedAt': t,
           'hadCrisisFlag': s['hadCrisisFlag'] or crisis}
    if first:
        upd['title'] = text[:40]
    if mem_on and not crisis and not s.get('episodeOpen'):
        upd.update({'episodeOpen': True, 'episodeStart': t})
    b.update(db.collection('chat_sessions').document(sid), upd)
    b.set(db.collection('chat_summaries').document(sid), {'studentId': u['uid'], 'sessionId': sid, 'topics': topics, 'messageCount': upd['messageCount'],
                                                          'crisisFlag': upd['hadCrisisFlag'], 'from': s['createdAt'], 'to': t, 'createdAt': s['createdAt']})
    await b.commit()
    bot = {'id': bref.id, 'answerType': r.get('answerType'), 'text': r['text'], 'sources': r.get('sources', []), 'confidence': r.get('confidence'),
           'suggestedFollowUps': r.get('suggestedFollowUps', []), 'language': lang, 'supportPrompt': prompt}
    if first:
        bot['disclaimer'] = tr('ai_disclaimer' if r.get('answerType') == 'generated' else 'edu_disclaimer', lang)
    if mem_on and not crisis:
        bg.add_task(chatmemory.post_response, db, u['uid'], sid)
    return ok({'userMessageId': uref.id, 'botMessage': bot})


@router.delete('/chat/sessions/{sid}')
async def delete(sid: str, u=ST, db=Depends(get_db)):
    await own(db, sid, u['uid'])
    await db.recursive_delete(db.collection('chat_sessions').document(sid))
    await db.collection('chat_summaries').document(sid).delete()
    return ok({'deleted': True})


@router.post('/chat/messages/{mid}/feedback', status_code=201)
async def feedback(mid: str, body: Feedback, u=ST, db=Depends(get_db)):
    await own(db, body.session_id, u['uid'])
    m = await db.collection(f'chat_sessions/{body.session_id}/messages').document(mid).get()
    if not m.exists:
        raise AppError(404, 'not_found')
    await db.collection('chat_feedback').add({'studentId': u['uid'], 'sessionId': body.session_id, 'messageId': mid, 'helpful': body.helpful,
                                              'reason': body.reason, 'createdAt': now()})
    return ok({'saved': True})


@router.get('/chat/memory')
async def get_memory(u=ST, db=Depends(get_db)):
    m = await getd(db, 'chat_memory', u['uid'])
    eps = sorted(await listd(qry(db, 'chat_episodes', ('studentId', '==', u['uid']))), key=lambda e: e['endedAt'], reverse=True)[:10]
    return ok({'enabled': await chatmemory.memory_enabled(db, u['uid']), 'memory': {k: m.get(k) for k in ('summary', 'patterns', 'facts', 'topics', 'episodes', 'updatedAt')} if m else None,
               'episodes': [{k: e.get(k) for k in ('id', 'summary', 'topics', 'moodAvg', 'endedAt')} for e in eps]})


@router.delete('/chat/memory')
async def forget_memory(u=ST, db=Depends(get_db)):
    await chatmemory.forget(db, u['uid'])
    return ok({'deleted': True})
