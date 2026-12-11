from fastapi import APIRouter, Depends, Query

from ..core.audit import write_audit
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import require_roles, set_role, token_claims
from ..core.store import getd, listd, qry
from ..core.utils import now, ok, sha
from ..schemas import GuardianConsentUpdate, ParentPatch, ParentRegister
from ..services.appconfig import get_config
from ..services.i18n import tr
from ..services.notifications import notify

router = APIRouter(tags=['parents'])
PAR = Depends(require_roles('parent'))
SUMMARY_FIELDS = ('studentId', 'weekStart', 'engagement', 'habits', 'trend', 'counselling', 'computedAt')


def norm(p):
    return ''.join(c for c in (p or '') if c.isdigit())[-10:]


@router.post('/parents/register', status_code=201)
async def register(body: ParentRegister, tok=Depends(token_claims), db=Depends(get_db)):
    if tok.get('role'):
        raise AppError(409, 'conflict')
    if not tok.get('phone_number'):
        raise AppError(403, 'phone_not_verified')
    invs = await listd(qry(db, 'guardian_invites', ('codeHash', '==', sha(body.invite_code.strip().upper()))))
    inv = next((i for i in invs if i['status'] == 'sent'), None)
    if not inv:
        raise AppError(404, 'invite_invalid')
    ref = db.collection('guardian_invites').document(inv['id'])
    if inv['expiresAt'] < now():
        await ref.update({'status': 'expired'})
        raise AppError(410, 'invite_expired')
    if inv['attempts'] >= 5:
        raise AppError(429, 'invite_locked')
    c = inv['contact']
    match = norm(tok['phone_number']) == norm(c['phone']) if c.get('phone') else (tok.get('email_verified') and tok.get('email') == c.get('email'))
    if not match:
        await ref.update({'attempts': inv['attempts'] + 1})
        raise AppError(403, 'contact_mismatch')
    uid, t = tok['uid'], now()
    sid = inv['studentId']
    b = db.batch()
    b.set(db.collection('users').document(uid), {'uid': uid, 'role': 'parent', 'email': tok.get('email'), 'phone': tok['phone_number'], 'displayName': tok.get('name') or 'Parent',
                                                  'status': 'active', 'locale': body.preferred_language, 'timezone': 'Asia/Kolkata', 'createdAt': t, 'updatedAt': t, 'lastLoginAt': t}, merge=True)
    b.set(db.collection('parent_profiles').document(uid), {'uid': uid, 'relation': inv['relation'], 'phone': tok['phone_number'], 'preferredLanguage': body.preferred_language,
                                                           'notificationPrefs': {'crisis': True, 'weeklySummary': True}, 'createdAt': t, 'updatedAt': t}, merge=True)
    b.set(db.collection('parent_links').document(f'{sid}_{uid}'), {'studentId': sid, 'parentId': uid, 'relation': inv['relation'], 'status': 'active', 'verifiedAt': t,
                                                                   'verificationMethod': 'phone_otp', 'scopes': {'progressSummary': True, 'crisisAlerts': True}, 'createdAt': t, 'updatedAt': t})
    b.update(ref, {'status': 'used'})
    await b.commit()
    await set_role(uid, 'parent')
    return ok({'uid': uid, 'role': 'parent', 'studentId': sid})


@router.get('/parents/me')
async def me(p=PAR, db=Depends(get_db)):
    return ok({'user': await getd(db, 'users', p.uid), 'profile': await getd(db, 'parent_profiles', p.uid)})


@router.patch('/parents/me')
async def patch_me(body: ParentPatch, p=PAR, db=Depends(get_db)):
    upd = {}
    if body.preferred_language:
        upd['preferredLanguage'] = body.preferred_language
    if body.notification_prefs:
        prefs = {k: v for k, v in body.notification_prefs.items() if k in ('crisis', 'weeklySummary')}
        mins = [l for l in await listd(qry(db, 'parent_links', ('parentId', '==', p.uid), ('status', '==', 'active')))
                if (await getd(db, 'student_profiles', l['studentId']) or {}).get('isMinor')]
        if mins and prefs.get('crisis') is False:
            raise AppError(403, 'crisis_notice_required_for_minor')
        upd.update({f'notificationPrefs.{k}': v for k, v in prefs.items()})
    if upd:
        await db.collection('parent_profiles').document(p.uid).update({**upd, 'updatedAt': now()})
    return ok({'updated': list(upd)})


async def link_guard(db, p, sid):
    l = await getd(db, 'parent_links', f'{sid}_{p.uid}')
    if not l or l['status'] != 'active':
        await write_audit(db, p.uid, 'parent', 'read:parent_view', sid, 'denied')
        raise AppError(403, 'not_linked')
    prof = await getd(db, 'student_profiles', sid) or {}
    if not prof.get('isMinor'):
        cons = await getd(db, 'consents', sid) or {}
        if not cons.get('scopes', {}).get('parentProgress'):
            await write_audit(db, p.uid, 'parent', 'read:parentProgress', sid, 'denied')
            raise AppError(403, 'consent_not_granted', details={'scope': 'parentProgress'})
    elif not l['scopes'].get('progressSummary'):
        raise AppError(403, 'consent_not_granted')
    return l


@router.get('/parents/children')
async def children(p=PAR, db=Depends(get_db)):
    out = []
    for l in await listd(qry(db, 'parent_links', ('parentId', '==', p.uid), ('status', '==', 'active'))):
        sid = l['studentId']
        u, prof, g = await getd(db, 'users', sid) or {}, await getd(db, 'student_profiles', sid) or {}, await getd(db, 'guardian_consents', sid)
        out.append({'studentId': sid, 'relation': l['relation'], 'displayName': u.get('displayName'), 'accountStatus': u.get('status'),
                    'isMinor': prof.get('isMinor'), 'guardianConsent': g['status'] if g else None})
    return ok(out)


@router.put('/parents/children/{student_id}/guardian-consent')
async def guardian_consent(student_id: str, body: GuardianConsentUpdate, p=PAR, db=Depends(get_db)):
    l = await getd(db, 'parent_links', f'{student_id}_{p.uid}')
    if not l or l['status'] != 'active':
        raise AppError(403, 'not_linked')
    prof = await getd(db, 'student_profiles', student_id) or {}
    if not prof.get('isMinor'):
        raise AppError(409, 'not_a_minor')
    cfg = await get_config(db)
    t = now()
    purposes = body.purposes or {k: True for k in ('screening', 'moodTracking', 'activityTracking', 'chatbot', 'counselling')}
    gref, uref = db.collection('guardian_consents').document(student_id), db.collection('users').document(student_id)
    u = await getd(db, 'users', student_id) or {}
    if body.status == 'granted':
        await gref.set({'studentId': student_id, 'status': 'granted', 'grantedBy': p.uid, 'grantedAt': t, 'purposes': purposes, 'policyVersion': cfg['policyVersion'], 'updatedAt': t}, merge=True)
        if u.get('status') == 'pending_guardian_consent':
            await uref.update({'status': 'active', 'updatedAt': t})
        key = 'guardian_granted'
    else:
        await gref.set({'status': 'withdrawn', 'withdrawnAt': t, 'updatedAt': t}, merge=True)
        if u.get('status') == 'active':
            await uref.update({'status': 'pending_guardian_consent', 'updatedAt': t})
        key = 'guardian_withdrawn'
    await write_audit(db, p.uid, 'parent', f'guardian_consent:{body.status}', student_id)
    await notify(db, student_id, 'request_update', 'MindFull', tr(key, u.get('locale', 'en')), urgent=True)
    return ok(await getd(db, 'guardian_consents', student_id))


@router.get('/parents/children/{student_id}/progress')
async def progress(student_id: str, p=PAR, db=Depends(get_db)):
    await link_guard(db, p, student_id)
    docs = await listd(qry(db, 'parent_summaries', ('studentId', '==', student_id)))
    docs.sort(key=lambda x: x['weekStart'], reverse=True)
    await write_audit(db, p.uid, 'parent', 'read:parent_summary', student_id)
    return ok({k: docs[0][k] for k in SUMMARY_FIELDS if k in docs[0]} if docs else None)


@router.get('/parents/children/{student_id}/progress/history')
async def history(student_id: str, weeks: int = Query(12, ge=1, le=52), p=PAR, db=Depends(get_db)):
    await link_guard(db, p, student_id)
    docs = await listd(qry(db, 'parent_summaries', ('studentId', '==', student_id)))
    docs.sort(key=lambda x: x['weekStart'], reverse=True)
    await write_audit(db, p.uid, 'parent', 'read:parent_summary_history', student_id)
    return ok([{k: x[k] for k in SUMMARY_FIELDS if k in x} for x in docs[:weeks]])


@router.get('/parents/children/{student_id}/support-info')
async def support_info(student_id: str, p=PAR, db=Depends(get_db)):
    l = await getd(db, 'parent_links', f'{student_id}_{p.uid}')
    if not l or l['status'] != 'active':
        raise AppError(403, 'not_linked')
    cfg = await get_config(db)
    pp = await getd(db, 'parent_profiles', p.uid) or {}
    arts = [r for r in await listd(qry(db, 'resources', ('active', '==', True), ('audience', '==', 'parent'))) if r['language'] == pp.get('preferredLanguage', 'en')]
    return ok({'helplines': cfg['helplines'], 'campusEmergency': cfg.get('campusEmergency'), 'articles': arts})
