from datetime import datetime, time as dtime, timedelta, timezone
from zoneinfo import ZoneInfo

from google.cloud import firestore

from ..core.store import getd, listd, qry
from ..core.utils import now
from .notifications import notify
from .i18n import tr

DAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']
WEIGHTS = {'routine': (40, 25, 20, 10, 5), 'urgent': (25, 20, 10, 35, 10)}
WINDOW = {'urgent': timedelta(minutes=30), 'soon': timedelta(hours=4), 'routine': timedelta(hours=24)}
MAX_ATTEMPTS = 3


def hours_until(t, n):
    return max(0.0, (t - n).total_seconds() / 3600) if t else 168.0


def score(c, req, student, n):
    w_spec, w_lang, w_load, w_slot, w_cont = WEIGHTS['urgent' if req['urgency'] == 'urgent' else 'routine']
    spec = 1.0 if req['reasonCategory'] in c['specialisations'] else 0.0
    lang = 1.0 if req.get('preferredLanguage', student.get('locale', 'en')) in c['languages'] else 0.0
    load = 1 - (c['activeStudentCount'] + c['pendingAssignments']) / max(1, c['maxActiveStudents'])
    slot = max(0.0, 1 - hours_until(c.get('earliestSlot'), n) / 168) if c.get('earliestSlot') else 0.0
    cont = 1.0 if c['uid'] in student.get('previousCounsellors', []) else 0.0
    return w_spec * spec + w_lang * lang + w_load * load + w_slot * slot + w_cont * cont


async def earliest_slot(db, cid, start, horizon_h=168):
    av = await getd(db, 'counsellor_availability', cid)
    if not av:
        return None
    tz = ZoneInfo(av.get('timezone', 'Asia/Kolkata'))
    end = start + timedelta(hours=horizon_h)
    booked = [(a['startAt'], a['endAt']) for a in await listd(qry(db, 'appointments', ('counsellorId', '==', cid), ('startAt', '>=', start), ('startAt', '<=', end)))
              if a['status'] in ('scheduled', 'in_progress')]
    closed = {e['date'] for e in av.get('exceptions', []) if e.get('closed')}
    slot, step = av.get('slotMinutes', 45), av.get('slotMinutes', 45) + av.get('bufferMinutes', 15)
    for i in range(horizon_h // 24 + 2):
        day = (start.astimezone(tz) + timedelta(days=i)).date()
        if day.isoformat() in closed:
            continue
        for w in av.get('weekly', {}).get(DAYS[day.weekday()], []):
            h, m = map(int, w['from'].split(':'))
            eh, em = map(int, w['to'].split(':'))
            t, wend = datetime.combine(day, dtime(h, m), tz), datetime.combine(day, dtime(eh, em), tz)
            while t + timedelta(minutes=slot) <= wend:
                te = t + timedelta(minutes=slot)
                if start < t <= end and not any(t < be and te > bs for bs, be in booked):
                    return t.astimezone(timezone.utc)
                t += timedelta(minutes=step)
    return None


async def release_pending(db, cid):
    await db.collection('counsellor_profiles').document(cid).set({'pendingAssignments': firestore.Increment(-1)}, merge=True)


async def assign(db, rid):
    req = await getd(db, 'counselling_requests', rid)
    if not req or req['status'] != 'pending' or req.get('assignedCounsellorId'):
        return None
    student = await getd(db, 'users', req['studentId']) or {}
    tried = req.get('triedCounsellorIds', [])
    n = now()
    if len(tried) >= MAX_ATTEMPTS:
        await db.collection('counselling_requests').document(rid).update({'unassigned': True, 'updatedAt': n})
        return None
    links = await listd(qry(db, 'counsellor_links', ('studentId', '==', req['studentId'])))
    student['previousCounsellors'] = [x['counsellorId'] for x in links]
    lang = req.get('preferredLanguage') or student.get('locale', 'en')
    cands = []
    for c in await listd(db.collection('counsellor_profiles')):
        c['uid'] = c['id']
        if not c.get('acceptingNewStudents') or c['id'] in tried:
            continue
        if c.get('activeStudentCount', 0) + c.get('pendingAssignments', 0) >= c.get('maxActiveStudents', 40):
            continue
        if lang not in c.get('languages', []) and 'en' not in c.get('languages', []):
            continue
        c.setdefault('activeStudentCount', 0)
        c.setdefault('pendingAssignments', 0)
        c.setdefault('maxActiveStudents', 40)
        c.setdefault('specialisations', [])
        c['earliestSlot'] = await earliest_slot(db, c['id'], n)
        cands.append(c)
    urgent = req['urgency'] == 'urgent'
    strict = [c for c in cands if (c['earliestSlot'] and (not urgent or c['earliestSlot'] <= n + timedelta(hours=24))) or (urgent and c.get('onDuty'))]
    pool = strict or cands
    if not pool:
        await db.collection('counselling_requests').document(rid).update({'unassigned': True, 'updatedAt': n})
        return None
    pool.sort(key=lambda c: (-score(c, {**req, 'preferredLanguage': lang}, student, n), c.get('lastAssignedAt') or datetime.min.replace(tzinfo=timezone.utc)))
    best = pool[0]
    rref, cref = db.collection('counselling_requests').document(rid), db.collection('counsellor_profiles').document(best['id'])

    @firestore.async_transactional
    async def commit(tx):
        cur = await rref.get(transaction=tx)
        x = cur.to_dict()
        if x['status'] != 'pending' or x.get('assignedCounsellorId'):
            return False
        tx.update(rref, {'assignedCounsellorId': best['id'], 'triedCounsellorIds': firestore.ArrayUnion([best['id']]),
                         'assignmentMethod': 'auto' if not tried else 'reassigned', 'assignedAt': n, 'unassigned': False, 'updatedAt': n})
        tx.update(cref, {'pendingAssignments': firestore.Increment(1), 'lastAssignedAt': n})
        return True

    if not await commit(db.transaction()):
        return None
    await notify(db, best['id'], 'request_update', tr('new_request'), tr('new_request'), {'requestId': rid}, urgent=urgent)
    return best['id']


async def sweep(db):
    n, c = now(), 0
    for r in await listd(qry(db, 'counselling_requests', ('status', '==', 'pending'))):
        cid = r.get('assignedCounsellorId')
        if cid and r.get('assignedAt') and n - r['assignedAt'] > WINDOW[r['urgency']]:
            await release_pending(db, cid)
            await db.collection('counselling_requests').document(r['id']).update({'assignedCounsellorId': None, 'updatedAt': n})
            await assign(db, r['id'])
            c += 1
        elif not cid and not r.get('unassigned'):
            await assign(db, r['id'])
            c += 1
    return c
