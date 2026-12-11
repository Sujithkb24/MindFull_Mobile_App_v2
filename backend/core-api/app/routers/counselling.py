from datetime import timedelta

from fastapi import APIRouter, Depends, Query

from ..core.deps import idem_get, idem_key, idem_put
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import page
from ..core.security import student
from ..core.store import getd, listd, qry
from ..core.utils import clean, now, ok
from ..schemas import CancelIn, CounsellingRequestIn, ReasonIn
from ..services import assignment, booking
from ..services.i18n import tr
from ..services.notifications import notify

router = APIRouter(tags=['counselling'])
ST, ST_ANY = Depends(student()), Depends(student(True))


async def create_request(db, u, body, tried=()):
    t = now()
    ref = db.collection('counselling_requests').document()
    doc = {'studentId': u['uid'], 'reasonCategory': body.reason_category, 'note': clean(body.note) if body.note else None, 'urgency': body.urgency,
           'preferredMode': body.preferred_mode, 'preferredLanguage': body.preferred_language, 'preferredWindows': body.preferred_windows,
           'status': 'pending', 'source': body.source, 'triedCounsellorIds': list(tried), 'unassigned': False, 'createdAt': t, 'updatedAt': t}
    await ref.set(doc)
    await assignment.assign(db, ref.id)
    return {k: v for k, v in (await getd(db, 'counselling_requests', ref.id)).items() if k not in ('assignedCounsellorId', 'triedCounsellorIds')}


@router.post('/counselling/requests', status_code=201)
async def request_counselling(body: CounsellingRequestIn, key=Depends(idem_key), u=ST_ANY, db=Depends(get_db)):
    if u['status'] == 'pending_guardian_consent' and body.source != 'crisis_alert':
        raise AppError(403, 'guardian_consent_required')
    prev = await idem_get(db, u['uid'], key)
    if prev:
        return prev
    open_ = [r for r in await listd(qry(db, 'counselling_requests', ('studentId', '==', u['uid']))) if r['status'] in ('pending', 'accepted')]
    if open_:
        raise AppError(409, 'conflict', 'open_request_exists')
    if body.source == 'crisis_alert':
        body.urgency = 'urgent'
    out = ok(await create_request(db, u, body))
    await idem_put(db, u['uid'], key, 'counselling.request', out, 201)
    return out


def hide(r):
    return {k: v for k, v in r.items() if k not in ('assignedCounsellorId', 'triedCounsellorIds', 'unassigned')}


@router.get('/counselling/requests')
async def my_requests(limit: int = Query(20, ge=1, le=100), cursor: str | None = None, u=ST_ANY, db=Depends(get_db)):
    q = qry(db, 'counselling_requests', ('studentId', '==', u['uid'])).order_by('createdAt', direction='DESCENDING')
    items, nxt = await page(db, q, 'counselling_requests', limit, cursor)
    return ok([hide(i) for i in items], nextCursor=nxt)


@router.patch('/counselling/requests/{rid}')
async def cancel_request(rid: str, body: CancelIn, u=ST_ANY, db=Depends(get_db)):
    r = await getd(db, 'counselling_requests', rid)
    if not r or r['studentId'] != u['uid']:
        raise AppError(404, 'not_found')
    if r['status'] != 'pending':
        raise AppError(409, 'conflict', 'only_pending_can_be_cancelled')
    if r.get('assignedCounsellorId'):
        await assignment.release_pending(db, r['assignedCounsellorId'])
    await db.collection('counselling_requests').document(rid).update({'status': 'cancelled', 'assignedCounsellorId': None, 'updatedAt': now()})
    return ok({'id': rid, 'status': 'cancelled'})


@router.get('/students/me/counsellor')
async def my_counsellor(u=ST, db=Depends(get_db)):
    links = await listd(qry(db, 'counsellor_links', ('studentId', '==', u['uid']), ('status', '==', 'active')))
    if not links:
        return ok(None)
    cid = links[0]['counsellorId']
    cu, cp = await getd(db, 'users', cid) or {}, await getd(db, 'counsellor_profiles', cid) or {}
    return ok({'id': cid, 'name': cu.get('displayName'), 'title': cp.get('title'), 'languages': cp.get('languages'),
               'specialisations': cp.get('specialisations'), 'bio': cp.get('bio'), 'identityRevealed': links[0].get('identityRevealed', False)})


@router.post('/counselling/counsellor-change', status_code=201)
async def change(u=ST, db=Depends(get_db)):
    links = await listd(qry(db, 'counsellor_links', ('studentId', '==', u['uid']), ('status', '==', 'active')))
    if not links:
        raise AppError(409, 'conflict', 'no_active_counsellor')
    if [r for r in await listd(qry(db, 'counselling_requests', ('studentId', '==', u['uid']))) if r['status'] == 'pending']:
        raise AppError(409, 'conflict', 'open_request_exists')
    body = CounsellingRequestIn(reason_category='other')
    return ok(await create_request(db, u, body, tried=[l['counsellorId'] for l in links]))


@router.post('/counselling/links/{cid}/reveal-identity')
async def reveal(cid: str, u=ST, db=Depends(get_db)):
    ref = db.collection('counsellor_links').document(f'{u["uid"]}_{cid}')
    l = await ref.get()
    if not l.exists or l.to_dict()['status'] != 'active':
        raise AppError(404, 'not_found')
    await ref.update({'identityRevealed': True, 'revealedAt': now(), 'updatedAt': now()})
    return ok({'identityRevealed': True})


@router.get('/counselling/appointments')
async def appointments(limit: int = Query(20, ge=1, le=100), cursor: str | None = None, u=ST, db=Depends(get_db)):
    q = qry(db, 'appointments', ('studentId', '==', u['uid'])).order_by('startAt', direction='DESCENDING')
    items, nxt = await page(db, q, 'appointments', limit, cursor)
    return ok(items, nextCursor=nxt)


async def own_appt(db, aid, uid):
    a = await getd(db, 'appointments', aid)
    if not a or a['studentId'] != uid:
        raise AppError(404, 'not_found')
    return a


@router.post('/counselling/appointments/{aid}/cancel')
async def cancel_appt(aid: str, body: ReasonIn, u=ST, db=Depends(get_db)):
    a = await own_appt(db, aid, u['uid'])
    if a['status'] != 'scheduled':
        raise AppError(409, 'conflict')
    if a['startAt'] - now() < timedelta(hours=1):
        raise AppError(409, 'too_late_to_cancel')
    await booking.cancel(db, a, u['uid'], clean(body.reason or '', 300))
    await notify(db, a['counsellorId'], 'request_update', 'MindFull', 'An appointment was cancelled.', {'appointmentId': aid})
    return ok({'id': aid, 'status': 'cancelled'})


@router.post('/counselling/appointments/{aid}/reschedule-request')
async def reschedule_request(aid: str, body: ReasonIn, u=ST, db=Depends(get_db)):
    a = await own_appt(db, aid, u['uid'])
    if a['status'] != 'scheduled':
        raise AppError(409, 'conflict')
    await notify(db, a['counsellorId'], 'request_update', 'MindFull', tr('reschedule_request'), {'appointmentId': aid})
    return ok({'sent': True})
