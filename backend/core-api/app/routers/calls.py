from datetime import timedelta

from fastapi import APIRouter, Depends

from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import require_roles
from ..core.store import getd
from ..core.utils import now, ok
from ..schemas import RoomIn
from ..services.calls import turn_credentials
from ..services.notifications import notify

router = APIRouter(tags=['calls'])
SC = Depends(require_roles('student', 'counsellor'))


def window_ok(a, t):
    return a['startAt'] - timedelta(minutes=10) <= t <= a['endAt'] + timedelta(minutes=30)


async def load_room(db, rid, uid):
    r = await getd(db, 'call_rooms', rid)
    if not r or uid not in r['participants']:
        raise AppError(403, 'not_participant')
    return r


@router.post('/calls/rooms', status_code=201)
async def open_room(body: RoomIn, c=Depends(require_roles('counsellor')), db=Depends(get_db)):
    a = await getd(db, 'appointments', body.appointment_id)
    if not a or a['counsellorId'] != c.uid:
        raise AppError(404, 'not_found')
    if a['status'] not in ('scheduled', 'in_progress') or a['mode'] == 'in_person':
        raise AppError(409, 'conflict', 'appointment_not_callable')
    t = now()
    if not window_ok(a, t):
        raise AppError(409, 'outside_call_window')
    existing = await getd(db, 'call_rooms', a['id'])
    if existing and existing['status'] != 'ended':
        return ok(existing)
    link = await getd(db, 'counsellor_links', f'{a["studentId"]}_{c.uid}') or {}
    doc = {'appointmentId': a['id'], 'studentId': a['studentId'], 'counsellorId': c.uid, 'participants': [a['studentId'], c.uid],
           'mediaMode': 'video' if link.get('identityRevealed') else 'audio', 'status': 'waiting', 'joined': {}, 'openedAt': t,
           'expiresAt': a['endAt'] + timedelta(hours=24), 'createdAt': t}
    await db.collection('call_rooms').document(a['id']).set(doc)
    await db.collection('appointments').document(a['id']).update({'roomId': a['id'], 'updatedAt': t})
    await notify(db, a['studentId'], 'appointment_reminder', 'MindFull', 'Your counsellor opened the session room.', {'roomId': a['id']}, urgent=True)
    return ok({**doc, 'id': a['id']})


@router.post('/calls/rooms/{rid}/join')
async def join(rid: str, p=SC, db=Depends(get_db)):
    r = await load_room(db, rid, p.uid)
    a = await getd(db, 'appointments', r['appointmentId'])
    t = now()
    if r['status'] == 'ended' or not window_ok(a, t):
        raise AppError(409, 'room_closed')
    other = next(x for x in r['participants'] if x != p.uid)
    if r['status'] == 'waiting' and not r.get('joined') and r['openedAt'] + timedelta(minutes=15) < t:
        await db.collection('call_rooms').document(rid).update({'status': 'ended', 'endedAt': t})
        raise AppError(410, 'room_closed', 'nobody_joined_in_time')
    upd = {f'joined.{p.uid}': t}
    both = other in r.get('joined', {})
    if both and r['status'] != 'active':
        upd.update({'status': 'active', 'startedAt': t})
        await db.collection('appointments').document(a['id']).update({'status': 'in_progress', 'updatedAt': t})
    await db.collection('call_rooms').document(rid).update(upd)
    return ok({'room': await getd(db, 'call_rooms', rid), 'waiting': not both, 'otherParticipantWaiting': both})


@router.get('/calls/rooms/{rid}/ice-servers')
async def ice(rid: str, p=SC, db=Depends(get_db)):
    await load_room(db, rid, p.uid)
    return ok(turn_credentials(p.uid))


@router.post('/calls/rooms/{rid}/video')
async def enable_video(rid: str, p=Depends(require_roles('student')), db=Depends(get_db)):
    await load_room(db, rid, p.uid)
    await db.collection('call_rooms').document(rid).update({'mediaMode': 'video'})
    return ok({'mediaMode': 'video'})


@router.post('/calls/rooms/{rid}/end')
async def end(rid: str, p=SC, db=Depends(get_db)):
    r = await load_room(db, rid, p.uid)
    t = now()
    if r['status'] == 'ended':
        return ok(r)
    dur = int((t - r['startedAt']).total_seconds()) if r.get('startedAt') else 0
    await db.collection('call_rooms').document(rid).update({'status': 'ended', 'endedAt': t, 'endedBy': p.uid, 'durationSec': dur})
    if dur:
        await db.collection('appointments').document(r['appointmentId']).update({'status': 'completed', 'updatedAt': t})
    return ok({'id': rid, 'status': 'ended', 'durationSec': dur})
