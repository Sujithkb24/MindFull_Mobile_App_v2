from datetime import timedelta

from fastapi import APIRouter, Depends, Query
from google.cloud import firestore

from ..core.audit import write_audit
from ..core.consent import authorize_student_access, student_card
from ..core.crypto import keys
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import mem_page
from ..core.security import require_roles
from ..core.store import getd, listd, qry
from ..core.utils import clean, now, ok, tz_today
from ..schemas import (AppointmentIn, AppointmentPatch, AvailabilityIn, FollowUpIn, FollowUpPatch, NoteIn, NotePatch, ReasonIn, ResolveIn)
from ..services import assignment, booking
from ..services.i18n import tr
from ..services.notifications import notify

router = APIRouter(prefix='/counsellor', tags=['counsellor'])
C = Depends(require_roles('counsellor'))
URG = {'urgent': 0, 'soon': 1, 'routine': 2}


@router.get('/dashboard/summary')
async def summary(c=C, db=Depends(get_db)):
    reqs = [r for r in await listd(qry(db, 'counselling_requests', ('assignedCounsellorId', '==', c.uid))) if r['status'] in ('pending', 'accepted')]
    today = tz_today()
    start = now().replace(hour=0, minute=0, second=0, microsecond=0) - timedelta(hours=6)
    appts = [a for a in await listd(qry(db, 'appointments', ('counsellorId', '==', c.uid), ('startAt', '>=', start), ('startAt', '<', start + timedelta(hours=36))))
             if a['status'] == 'scheduled' and a['startAt'].astimezone().date() >= today - timedelta(days=1)]
    alerts = [a for a in await listd(qry(db, 'crisis_alerts', ('notifiedCounsellorIds', 'array_contains', c.uid))) if a['status'] in ('open', 'acknowledged', 'in_progress')]
    links = await listd(qry(db, 'counsellor_links', ('counsellorId', '==', c.uid), ('status', '==', 'active')))
    fu = [f for f in await listd(qry(db, 'follow_ups', ('counsellorId', '==', c.uid), ('status', '==', 'open'))) if f['dueDate'] <= today.isoformat()]
    return ok({'openRequests': len([r for r in reqs if r['status'] == 'pending']), 'todaysAppointments': len(appts), 'openAlerts': len(alerts),
               'activeStudents': len(links), 'dueFollowUps': len(fu)})


@router.get('/requests')
async def requests(status: str | None = None, limit: int = Query(20, ge=1, le=100), cursor: str | None = None, c=C, db=Depends(get_db)):
    rows = await listd(qry(db, 'counselling_requests', ('assignedCounsellorId', '==', c.uid)))
    rows += await listd(qry(db, 'counselling_requests', ('unassigned', '==', True)))
    seen, out = set(), []
    for r in rows:
        if r['id'] in seen or r['status'] in ('cancelled', 'expired') or (status and r['status'] != status):
            continue
        if r['status'] == 'pending' and not r.get('assignedCounsellorId') and not r.get('unassigned'):
            continue
        seen.add(r['id'])
        link = await getd(db, 'counsellor_links', f'{r["studentId"]}_{c.uid}')
        r['student'] = await student_card(db, r['studentId'], link)
        r['claimable'] = bool(r.get('unassigned')) and not r.get('assignedCounsellorId')
        out.append({k: v for k, v in r.items() if k not in ('studentId', 'triedCounsellorIds')})
    out.sort(key=lambda r: (URG[r['urgency']], r['createdAt']))
    items, nxt = mem_page(out, limit, cursor)
    return ok(items, nextCursor=nxt)


async def own_request(db, rid, cid):
    r = await getd(db, 'counselling_requests', rid)
    if not r or r.get('assignedCounsellorId') != cid:
        raise AppError(404, 'not_found')
    return r


@router.post('/requests/{rid}/claim')
async def claim(rid: str, c=C, db=Depends(get_db)):
    r = await getd(db, 'counselling_requests', rid)
    if not r or r['status'] != 'pending' or not r.get('unassigned') or r.get('assignedCounsellorId'):
        raise AppError(409, 'conflict', 'not_claimable')
    await db.collection('counselling_requests').document(rid).update({
        'assignedCounsellorId': c.uid, 'assignmentMethod': 'claimed', 'unassigned': False, 'assignedAt': now(),
        'triedCounsellorIds': firestore.ArrayUnion([c.uid]), 'updatedAt': now()})
    await db.collection('counsellor_profiles').document(c.uid).set({'pendingAssignments': firestore.Increment(1)}, merge=True)
    return ok({'id': rid, 'status': 'pending', 'assignedToMe': True})


@router.post('/requests/{rid}/accept')
async def accept(rid: str, c=C, db=Depends(get_db)):
    r = await own_request(db, rid, c.uid)
    if r['status'] != 'pending':
        raise AppError(409, 'conflict')
    sid, t = r['studentId'], now()
    lref = db.collection('counsellor_links').document(f'{sid}_{c.uid}')
    old = await lref.get()
    fresh = not old.exists or old.to_dict()['status'] != 'active'
    origin = {'auto': 'auto_assigned', 'reassigned': 'reassigned', 'claimed': 'claimed'}.get(r.get('assignmentMethod'), 'auto_assigned')
    b = db.batch()
    b.update(db.collection('counselling_requests').document(rid), {'status': 'accepted', 'respondedAt': t, 'updatedAt': t})
    if fresh:
        b.set(lref, {'studentId': sid, 'counsellorId': c.uid, 'status': 'active', 'origin': origin, 'identityRevealed': False, 'startedAt': t, 'createdAt': t, 'updatedAt': t})
    b.set(db.collection('counsellor_profiles').document(c.uid), {'pendingAssignments': firestore.Increment(-1), 'activeStudentCount': firestore.Increment(1 if fresh else 0)}, merge=True)
    b.update(db.collection('student_profiles').document(sid), {'assignedCounsellorId': c.uid})
    await b.commit()
    u = await getd(db, 'users', sid) or {}
    await notify(db, sid, 'request_update', 'MindFull', tr('request_accepted', u.get('locale', 'en')), {'requestId': rid}, urgent=True)
    return ok({'id': rid, 'status': 'accepted'})


@router.post('/requests/{rid}/decline')
async def decline(rid: str, body: ReasonIn, c=C, db=Depends(get_db)):
    r = await own_request(db, rid, c.uid)
    if r['status'] != 'pending':
        raise AppError(409, 'conflict')
    await assignment.release_pending(db, c.uid)
    await db.collection('counselling_requests').document(rid).update({
        'assignedCounsellorId': None, 'declineReason': clean(body.reason or '', 300), 'respondedAt': now(), 'updatedAt': now()})
    await assignment.assign(db, rid)
    return ok({'id': rid, 'reassigned': True})


@router.get('/availability')
async def get_availability(c=C, db=Depends(get_db)):
    return ok(await getd(db, 'counsellor_availability', c.uid))


@router.put('/availability')
async def put_availability(body: AvailabilityIn, c=C, db=Depends(get_db)):
    doc = body.model_dump(by_alias=True, mode='json')
    limit = (tz_today() + timedelta(days=90)).isoformat()
    doc['exceptions'] = [e for e in doc['exceptions'] if str(e.get('date', '')) <= limit]
    await db.collection('counsellor_availability').document(c.uid).set({**doc, 'counsellorId': c.uid, 'updatedAt': now()})
    return ok(doc)


@router.post('/appointments', status_code=201)
async def create_appt(body: AppointmentIn, c=C, db=Depends(get_db)):
    link = await getd(db, 'counsellor_links', f'{body.student_id}_{c.uid}')
    if not link or link['status'] != 'active':
        raise AppError(403, 'not_linked')
    av = await getd(db, 'counsellor_availability', c.uid) or {}
    aid = await booking.book(db, c.uid, body.student_id, body.start_at, body.mode, body.location, body.request_id, av.get('slotMinutes', 45))
    await getd(db, 'users', body.student_id) or {}
    await notify(db, body.student_id, 'appointment_reminder', 'MindFull', 'A counselling session was scheduled.', {'appointmentId': aid}, urgent=True)
    return ok({'id': aid})


@router.patch('/appointments/{aid}')
async def patch_appt(aid: str, body: AppointmentPatch, c=C, db=Depends(get_db)):
    a = await getd(db, 'appointments', aid)
    if not a or a['counsellorId'] != c.uid:
        raise AppError(404, 'not_found')
    if body.start_at:
        if a['status'] != 'scheduled':
            raise AppError(409, 'conflict')
        await booking.move(db, a, body.start_at)
        await notify(db, a['studentId'], 'appointment_reminder', 'MindFull', 'Your session was rescheduled.', {'appointmentId': aid}, urgent=True)
    if body.status == 'cancelled':
        await booking.cancel(db, a, c.uid, clean(body.cancel_reason or '', 300))
        await notify(db, a['studentId'], 'appointment_reminder', 'MindFull', 'Your session was cancelled.', {'appointmentId': aid}, urgent=True)
    elif body.status:
        await db.collection('appointments').document(aid).update({'status': body.status, 'updatedAt': now()})
        if body.status == 'completed' and a.get('requestId'):
            await db.collection('counselling_requests').document(a['requestId']).update({'status': 'completed', 'updatedAt': now()})
    return ok(await getd(db, 'appointments', aid))


@router.get('/appointments')
async def list_appts(frm: str = Query(alias='from'), to: str | None = None, c=C, db=Depends(get_db)):
    from datetime import datetime
    try:
        f = datetime.fromisoformat(frm.replace('Z', '+00:00'))
        e = datetime.fromisoformat(to.replace('Z', '+00:00')) if to else f + timedelta(days=31)
    except ValueError:
        raise AppError(422, 'validation_error')
    rows = await listd(qry(db, 'appointments', ('counsellorId', '==', c.uid), ('startAt', '>=', f), ('startAt', '<=', e)).order_by('startAt'))
    for a in rows:
        link = await getd(db, 'counsellor_links', f'{a["studentId"]}_{c.uid}')
        a['student'] = await student_card(db, a['studentId'], link)
        a.pop('studentId')
    return ok(rows)


@router.get('/students')
async def students(c=C, db=Depends(get_db)):
    out = []
    for l in await listd(qry(db, 'counsellor_links', ('counsellorId', '==', c.uid), ('status', '==', 'active'))):
        card = await student_card(db, l['studentId'], l)
        st = await getd(db, 'student_stats', l['studentId']) or {}
        out.append({**card, 'linkedSince': l['startedAt'], 'lastActiveDate': st.get('lastActiveDate')})
    return ok(out)


async def scoped(db, c, sid, scope):
    link = await authorize_student_access(db, c, sid, scope)
    return link


@router.get('/students/{sid}/overview')
async def overview(sid: str, c=C, db=Depends(get_db)):
    link = await authorize_student_access(db, c, sid, None)
    sc = (await getd(db, 'consents', sid) or {}).get('scopes', {})
    out = {'student': await student_card(db, sid, link), 'scopesGranted': [k for k in ('screening', 'mood', 'activity', 'games', 'chatSummaries', 'assessmentDetails') if sc.get(k)]}
    since = (tz_today() - timedelta(days=7)).isoformat()
    if sc.get('screening'):
        out['screening'] = (await getd(db, 'student_stats', sid) or {}).get('latest', {})
    if sc.get('mood'):
        m = [x for x in await listd(qry(db, 'mood_logs', ('studentId', '==', sid))) if x['date'] >= since]
        out['mood'] = {'entries7d': len(m), 'avgMood7d': round(sum(x['mood'] for x in m) / len(m), 2) if m else None}
    if sc.get('activity'):
        h = [x for x in await listd(qry(db, 'health_daily', ('studentId', '==', sid))) if x['date'] >= since]
        sl = [x['sleep']['totalMinutes'] for x in h if x.get('sleep')]
        step_rows = [x for x in h if x.get('steps') is not None]
        out['activity'] = {'avgSteps7d': round(sum(x['steps'] for x in step_rows) / len(step_rows)) if step_rows else None,
                           'avgSleepHours7d': round(sum(sl) / len(sl) / 60, 2) if sl else None}
    if sc.get('games'):
        s = await getd(db, 'student_stats', sid) or {}
        out['games'] = {k: s.get(k) for k in ('gamesPlayed', 'breathingSessions', 'currentStreakDays', 'level')}
    if sc.get('chatSummaries'):
        cs = await listd(qry(db, 'chat_summaries', ('studentId', '==', sid)))
        out['chatSummaries'] = {'sessions': len(cs), 'topics': sorted({t for x in cs for t in x['topics']})[:10], 'crisisFlag': any(x['crisisFlag'] for x in cs)}
    for k in out['scopesGranted']:
        await write_audit(db, c.uid, c.role, f'read:{k}', sid, resource_type='overview')
    return ok(out)


@router.get('/students/{sid}/assessments')
async def assessments(sid: str, c=C, db=Depends(get_db)):
    await scoped(db, c, sid, 'screening')
    rows = await listd(qry(db, 'assessments', ('studentId', '==', sid)).order_by('submittedAt', direction='DESCENDING').limit(100))
    sc = (await getd(db, 'consents', sid) or {}).get('scopes', {})
    if sc.get('assessmentDetails'):
        return ok([{k: x[k] for k in ('id', 'instrumentId', 'totalScore', 'band', 'flags', 'answers', 'submittedAt')} for x in rows])
    return ok([{k: x[k] for k in ('id', 'instrumentId', 'totalScore', 'band', 'flags', 'submittedAt')} for x in rows])


@router.get('/students/{sid}/mood')
async def mood(sid: str, days: int = Query(30, ge=1, le=365), c=C, db=Depends(get_db)):
    await scoped(db, c, sid, 'mood')
    since = (tz_today() - timedelta(days=days)).isoformat()
    rows = sorted((x for x in await listd(qry(db, 'mood_logs', ('studentId', '==', sid))) if x['date'] >= since), key=lambda x: x['date'])
    return ok([{k: x.get(k) for k in ('date', 'mood', 'energy', 'stress', 'tags')} for x in rows])


@router.get('/students/{sid}/activity')
async def activity(sid: str, days: int = Query(30, ge=1, le=365), c=C, db=Depends(get_db)):
    await scoped(db, c, sid, 'activity')
    since = (tz_today() - timedelta(days=days)).isoformat()
    rows = sorted((x for x in await listd(qry(db, 'health_daily', ('studentId', '==', sid))) if x['date'] >= since), key=lambda x: x['date'])
    return ok([{'date': x['date'], 'steps': x.get('steps'), 'sleepMinutes': (x.get('sleep') or {}).get('totalMinutes')} for x in rows])


@router.get('/students/{sid}/games')
async def games(sid: str, c=C, db=Depends(get_db)):
    await scoped(db, c, sid, 'games')
    s = await getd(db, 'student_stats', sid) or {}
    rows = await listd(qry(db, 'game_sessions', ('studentId', '==', sid)).order_by('startedAt', direction='DESCENDING').limit(30))
    return ok({'stats': {k: s.get(k) for k in ('gamesPlayed', 'totalPlayMinutes', 'breathingSessions', 'level', 'byGame', 'currentStreakDays')},
               'recent': [{k: x[k] for k in ('gameType', 'score', 'durationSec', 'startedAt')} for x in rows]})


@router.get('/students/{sid}/chat-summaries')
async def chat_summaries(sid: str, c=C, db=Depends(get_db)):
    await scoped(db, c, sid, 'chatSummaries')
    rows = await listd(qry(db, 'chat_summaries', ('studentId', '==', sid)))
    return ok([{k: x[k] for k in ('topics', 'messageCount', 'crisisFlag', 'from', 'to')} for x in rows])


@router.get('/analytics/students/{sid}/trends')
async def trends(sid: str, days: int = Query(30, ge=7, le=180), c=C, db=Depends(get_db)):
    await authorize_student_access(db, c, sid, None)
    sc = (await getd(db, 'consents', sid) or {}).get('scopes', {})
    since = (tz_today() - timedelta(days=days)).isoformat()
    out = {}
    if sc.get('mood'):
        by = {}
        for x in await listd(qry(db, 'mood_logs', ('studentId', '==', sid))):
            if x['date'] >= since:
                by.setdefault(x['date'], []).append(x)
        out['mood'] = [{'date': k, 'mood': round(sum(y['mood'] for y in v) / len(v), 2), 'stress': (round(sum(y['stress'] for y in v if y.get('stress')) / max(1, len([y for y in v if y.get('stress')])), 2))} for k, v in sorted(by.items())]
    if sc.get('activity'):
        h = sorted((x for x in await listd(qry(db, 'health_daily', ('studentId', '==', sid))) if x['date'] >= since), key=lambda x: x['date'])
        out['steps'] = [{'date': x['date'], 'steps': x.get('steps')} for x in h if x.get('steps') is not None]
        out['sleep'] = [{'date': x['date'], 'hours': round(x['sleep']['totalMinutes'] / 60, 2)} for x in h if x.get('sleep')]
    if sc.get('screening'):
        a = sorted((x for x in await listd(qry(db, 'assessments', ('studentId', '==', sid))) if x['submittedAt'].date().isoformat() >= since), key=lambda x: x['submittedAt'])
        out['scores'] = [{'date': x['submittedAt'].date().isoformat(), 'instrumentId': x['instrumentId'], 'score': x['totalScore']} for x in a]
    for k in out:
        await write_audit(db, c.uid, c.role, f'read:{k}', sid, resource_type='trends')
    return ok(out)


def note_out(n):
    return {**{k: v for k, v in n.items() if k != 'content'}, 'content': keys().decrypt(n['content'])}


@router.post('/students/{sid}/notes', status_code=201)
async def add_note(sid: str, body: NoteIn, c=C, db=Depends(get_db)):
    await authorize_student_access(db, c, sid, None)
    t = now()
    ref = db.collection('counselling_notes').document()
    doc = {'counsellorId': c.uid, 'studentId': sid, 'appointmentId': body.appointment_id, 'content': keys().encrypt(body.content), 'tags': body.tags,
           'visibility': 'counsellor_only', 'createdAt': t, 'updatedAt': t}
    await ref.set(doc)
    return ok(note_out({**doc, 'id': ref.id}))


@router.get('/students/{sid}/notes')
async def list_notes(sid: str, c=C, db=Depends(get_db)):
    await authorize_student_access(db, c, sid, None)
    rows = await listd(qry(db, 'counselling_notes', ('counsellorId', '==', c.uid), ('studentId', '==', sid)))
    rows.sort(key=lambda n: n['createdAt'], reverse=True)
    return ok([note_out(n) for n in rows])


async def own_note(db, sid, nid, uid):
    n = await getd(db, 'counselling_notes', nid)
    if not n or n['counsellorId'] != uid or n['studentId'] != sid:
        raise AppError(404, 'not_found')
    return n


@router.patch('/students/{sid}/notes/{nid}')
async def patch_note(sid: str, nid: str, body: NotePatch, c=C, db=Depends(get_db)):
    await authorize_student_access(db, c, sid, None)
    await own_note(db, sid, nid, c.uid)
    upd = body.model_dump(exclude_none=True)
    if 'content' in upd:
        upd['content'] = keys().encrypt(upd['content'])
    await db.collection('counselling_notes').document(nid).update({**upd, 'updatedAt': now()})
    return ok(note_out(await getd(db, 'counselling_notes', nid)))


@router.delete('/students/{sid}/notes/{nid}')
async def del_note(sid: str, nid: str, c=C, db=Depends(get_db)):
    await authorize_student_access(db, c, sid, None)
    await own_note(db, sid, nid, c.uid)
    await db.collection('counselling_notes').document(nid).delete()
    return ok({'deleted': True})


@router.post('/follow-ups', status_code=201)
async def add_fu(body: FollowUpIn, c=C, db=Depends(get_db)):
    await authorize_student_access(db, c, body.student_id, None)
    t = now()
    ref = db.collection('follow_ups').document()
    doc = {'counsellorId': c.uid, 'studentId': body.student_id, 'appointmentId': body.appointment_id, 'task': clean(body.task, 300),
           'dueDate': body.due_date.isoformat(), 'status': 'open', 'createdAt': t, 'updatedAt': t}
    await ref.set(doc)
    return ok({**doc, 'id': ref.id})


@router.get('/follow-ups')
async def list_fu(status: str = 'open', c=C, db=Depends(get_db)):
    rows = [x for x in await listd(qry(db, 'follow_ups', ('counsellorId', '==', c.uid))) if x['status'] == status]
    for x in rows:
        link = await getd(db, 'counsellor_links', f'{x["studentId"]}_{c.uid}')
        x['student'] = await student_card(db, x['studentId'], link)
    rows.sort(key=lambda x: x['dueDate'])
    return ok(rows)


@router.patch('/follow-ups/{fid}')
async def patch_fu(fid: str, body: FollowUpPatch, c=C, db=Depends(get_db)):
    x = await getd(db, 'follow_ups', fid)
    if not x or x['counsellorId'] != c.uid:
        raise AppError(404, 'not_found')
    upd = body.model_dump(exclude_none=True, mode='json')
    await db.collection('follow_ups').document(fid).update({**upd, 'updatedAt': now()})
    return ok(await getd(db, 'follow_ups', fid))


async def alert_view(db, a, me):
    handler = a.get('assignedTo') == me
    out = {'id': a['id'], 'severity': a['severity'], 'status': a['status'], 'source': a['source'], 'instrumentId': a['trigger'].get('instrumentId'),
           'createdAt': a['createdAt'], 'acknowledgedAt': a.get('acknowledgedAt'), 'student': await student_card(db, a['studentId'], None, break_glass=handler)}
    if handler:
        u = await getd(db, 'users', a['studentId']) or {}
        out['student']['contact'] = {'email': u.get('email'), 'phone': u.get('phone')}
    return out


@router.get('/alerts')
async def alerts(c=C, db=Depends(get_db)):
    rows = [a for a in await listd(qry(db, 'crisis_alerts', ('notifiedCounsellorIds', 'array_contains', c.uid))) if a['status'] in ('open', 'acknowledged', 'in_progress')]
    rows.sort(key=lambda a: (a['severity'] != 'critical', a['createdAt']))
    return ok([await alert_view(db, a, c.uid) for a in rows])


@router.post('/alerts/{aid}/acknowledge')
async def acknowledge(aid: str, c=C, db=Depends(get_db)):
    a = await getd(db, 'crisis_alerts', aid)
    if not a or c.uid not in a.get('notifiedCounsellorIds', []):
        raise AppError(404, 'not_found')
    if a['status'] not in ('open', 'acknowledged'):
        raise AppError(409, 'conflict')
    if a.get('assignedTo') and a['assignedTo'] != c.uid:
        raise AppError(409, 'conflict', 'already_handled')
    t = now()
    await db.collection('crisis_alerts').document(aid).update({'status': 'acknowledged', 'assignedTo': c.uid, 'acknowledgedBy': c.uid, 'acknowledgedAt': t,
                                                              'identityRevealedToCounsellor': True, 'updatedAt': t})
    await write_audit(db, c.uid, c.role, 'break_glass:identity', a['studentId'], resource_type='crisis_alert', resource_id=aid)
    return ok(await alert_view(db, await getd(db, 'crisis_alerts', aid), c.uid))


@router.post('/alerts/{aid}/resolve')
async def resolve(aid: str, body: ResolveIn, c=C, db=Depends(get_db)):
    a = await getd(db, 'crisis_alerts', aid)
    if not a or a.get('assignedTo') != c.uid:
        raise AppError(404, 'not_found')
    st = 'false_positive' if body.false_positive else 'resolved'
    await db.collection('crisis_alerts').document(aid).update({'status': st, 'resolvedAt': now(), 'resolutionNote': clean(body.resolution_note or '', 500), 'updatedAt': now()})
    return ok({'id': aid, 'status': st})
