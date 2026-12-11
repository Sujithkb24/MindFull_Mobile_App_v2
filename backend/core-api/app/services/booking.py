from datetime import timedelta, timezone

from google.cloud import firestore

from ..core.errors import AppError
from ..core.store import listd, qry
from ..core.utils import now


def slot_id(cid, start):
    return f'{cid}_{start.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")}'


async def clashes(db, cid, start, end, exclude=None):
    rows = await listd(qry(db, 'appointments', ('counsellorId', '==', cid), ('startAt', '>', start - timedelta(hours=4)), ('startAt', '<', end)))
    return [a for a in rows if a['status'] in ('scheduled', 'in_progress') and a['endAt'] > start and a['id'] != exclude]


async def book(db, cid, sid, start, mode, location, request_id, slot_min):
    end = start + timedelta(minutes=slot_min)
    if start <= now():
        raise AppError(422, 'start_in_past')
    if await clashes(db, cid, start, end):
        raise AppError(409, 'conflict', 'slot_taken')
    aref = db.collection('appointments').document()
    lref = db.collection('appointment_slots').document(slot_id(cid, start))
    rref = db.collection('counselling_requests').document(request_id) if request_id else None
    t = now()

    @firestore.async_transactional
    async def run(tx):
        if (await lref.get(transaction=tx)).exists:
            raise AppError(409, 'conflict', 'slot_taken')
        tx.set(lref, {'appointmentId': aref.id, 'counsellorId': cid, 'startAt': start})
        tx.set(aref, {'studentId': sid, 'counsellorId': cid, 'requestId': request_id, 'startAt': start, 'endAt': end, 'mode': mode, 'location': location,
                      'status': 'scheduled', 'reminders': {'h24': False, 'h1': False}, 'createdAt': t, 'updatedAt': t})
        if rref:
            tx.update(rref, {'status': 'scheduled', 'updatedAt': t})

    await run(db.transaction())
    return aref.id


async def move(db, a, start):
    end = start + (a['endAt'] - a['startAt'])
    if start <= now():
        raise AppError(422, 'start_in_past')
    if await clashes(db, a['counsellorId'], start, end, exclude=a['id']):
        raise AppError(409, 'conflict', 'slot_taken')
    old = db.collection('appointment_slots').document(slot_id(a['counsellorId'], a['startAt']))
    new = db.collection('appointment_slots').document(slot_id(a['counsellorId'], start))
    aref = db.collection('appointments').document(a['id'])

    @firestore.async_transactional
    async def run(tx):
        if (await new.get(transaction=tx)).exists:
            raise AppError(409, 'conflict', 'slot_taken')
        tx.delete(old)
        tx.set(new, {'appointmentId': a['id'], 'counsellorId': a['counsellorId'], 'startAt': start})
        tx.update(aref, {'startAt': start, 'endAt': end, 'reminders': {'h24': False, 'h1': False}, 'updatedAt': now()})

    await run(db.transaction())


async def cancel(db, a, by, reason):
    await db.collection('appointment_slots').document(slot_id(a['counsellorId'], a['startAt'])).delete()
    await db.collection('appointments').document(a['id']).update({'status': 'cancelled', 'cancelledBy': by, 'cancelReason': reason, 'updatedAt': now()})
