import json
from datetime import timedelta

from fastapi.encoders import jsonable_encoder

from ..core.blob import blobs
from ..core.crypto import keys
from ..core.firebase import init
from ..core.store import getd, listd, qry
from ..core.utils import now, sha
from .i18n import tr
from .notifications import notify

STUDENT_COLLS = ['assessments', 'mood_logs', 'recommendations', 'chat_summaries', 'chat_feedback', 'game_sessions',
                 'student_achievements', 'health_daily', 'insights', 'counselling_requests', 'appointments', 'follow_ups',
                 'counsellor_links', 'crisis_alerts', 'parent_links', 'guardian_invites', 'parent_summaries', 'consent_events', 'rule_fires', 'chat_episodes']
RECURSIVE = ['chat_sessions', 'call_rooms']
BY_ID = ['users', 'student_profiles', 'consents', 'student_stats', 'guardian_consents', 'chat_memory']


async def build_export(db, uid):
    out = {}
    for c in STUDENT_COLLS + RECURSIVE:
        out[c] = await listd(qry(db, c, ('studentId', '==', uid)))
    for s in out['chat_sessions']:
        s['messages'] = await listd(db.collection(f'chat_sessions/{s["id"]}/messages'))
    for m in out['mood_logs']:
        if m.get('note'):
            m['note'] = keys().decrypt(m['note'])
    for c in BY_ID:
        out[c] = await getd(db, c, uid)
    if out['student_profiles']:
        out['student_profiles'].pop('dateOfBirth', None)
    path = f'exports/{uid}.json'
    blobs().put(path, json.dumps(jsonable_encoder(out), ensure_ascii=False).encode())
    u = out['users'] or {}
    await notify(db, uid, 'insight', 'MindFull', tr('export_ready', u.get('locale', 'en')), {'deepLink': '/export'}, urgent=True)
    return path


async def erase_user(db, uid):
    from firebase_admin import auth
    init()
    u = await getd(db, 'users', uid) or {}
    if u.get('role') == 'parent':
        for x in await listd(qry(db, 'parent_links', ('parentId', '==', uid))):
            await db.collection('parent_links').document(x['id']).delete()
        await db.collection('parent_profiles').document(uid).delete()
    else:
        for c in STUDENT_COLLS:
            for x in await listd(qry(db, c, ('studentId', '==', uid))):
                await db.collection(c).document(x['id']).delete()
        for c in RECURSIVE:
            for x in await listd(qry(db, c, ('studentId', '==', uid))):
                await db.recursive_delete(db.collection(c).document(x['id']))
        for c in BY_ID[1:]:
            await db.collection(c).document(uid).delete()
        for x in await listd(qry(db, 'counselling_notes', ('studentId', '==', uid))):
            await db.collection('counselling_notes').document(x['id']).delete()
    for c, f in (('user_devices', 'uid'), ('notifications', 'userId')):
        for x in await listd(qry(db, c, (f, '==', uid))):
            await db.collection(c).document(x['id']).delete()
    for x in await listd(qry(db, 'audit_logs', ('targetStudentId', '==', uid))):
        await db.collection('audit_logs').document(x['id']).update({'targetStudentId': 'erased:' + sha(uid)[:12]})
    await db.collection('users').document(uid).delete()
    try:
        auth.delete_user(uid)
    except Exception:
        pass


async def request_deletion(db, uid, revoke):
    t = now()
    await db.collection('users').document(uid).update({'status': 'deletion_pending', 'deletionAt': t + timedelta(days=7), 'updatedAt': t})
    await revoke(uid)
