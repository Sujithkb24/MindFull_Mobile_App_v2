from datetime import date as Date, timedelta

from fastapi import APIRouter, Depends, Query
from google.cloud.firestore_v1.base_query import FieldFilter

from ..core.crypto import keys
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import student
from ..core.store import getd, listd, qry
from ..core.utils import clean, now, ok, tz_today
from ..schemas import MoodIn, MoodPatch

router = APIRouter(tags=['mood'])
ST = Depends(student())


def out(m):
    m = dict(m)
    if m.get('note'):
        m['note'] = keys().decrypt(m['note'])
    return m


@router.post('/mood', status_code=201)
async def log(body: MoodIn, u=ST, db=Depends(get_db)):
    day = body.date or tz_today(u.get('timezone', 'Asia/Kolkata'))
    if day > tz_today(u.get('timezone', 'Asia/Kolkata')) + timedelta(days=1):
        raise AppError(422, 'date_in_future')
    t = now()
    ref = db.collection('mood_logs').document()
    doc = {'studentId': u['uid'], 'date': day.isoformat(), 'mood': body.mood, 'energy': body.energy, 'stress': body.stress,
           'tags': [clean(x, 30) for x in body.tags], 'note': keys().encrypt(clean(body.note)) if body.note else None,
           'loggedAt': t, 'createdAt': t, 'updatedAt': t}
    await ref.set(doc)
    return ok(out({**doc, 'id': ref.id}))


@router.get('/mood')
async def list_(frm: Date | None = Query(None, alias='from'), to: Date | None = None, u=ST, db=Depends(get_db)):
    q = qry(db, 'mood_logs', ('studentId', '==', u['uid']))
    if frm:
        q = q.where(filter=FieldFilter('date', '>=', frm.isoformat()))
    rows = [out(m) for m in await listd(q)]
    if to:
        rows = [m for m in rows if m['date'] <= to.isoformat()]
    rows.sort(key=lambda m: (m['date'], m['loggedAt']), reverse=True)
    return ok(rows[:500])


@router.get('/mood/stats')
async def stats(days: int = Query(30, ge=7, le=365), u=ST, db=Depends(get_db)):
    today = tz_today(u.get('timezone', 'Asia/Kolkata'))
    since = (today - timedelta(days=days)).isoformat()
    rows = [m for m in await listd(qry(db, 'mood_logs', ('studentId', '==', u['uid']))) if m['date'] >= since]
    by = {}
    for m in rows:
        by.setdefault(m['date'], []).append(m)
    daily = []
    for k in sorted(by):
        ms = by[k]
        st = [x['stress'] for x in ms if x.get('stress')]
        daily.append({'date': k, 'mood': round(sum(x['mood'] for x in ms) / len(ms), 2), 'stress': round(sum(st) / len(st), 2) if st else None, 'entries': len(ms)})
    for i, x in enumerate(daily):
        w = daily[max(0, i - 6):i + 1]
        x['mood7dAvg'] = round(sum(y['mood'] for y in w) / len(w), 2)
    tags = {}
    for m in rows:
        for tg in m.get('tags', []):
            tags[tg] = tags.get(tg, 0) + 1
    streak, d = 0, today if today.isoformat() in by else today - timedelta(days=1)
    while d.isoformat() in by:
        streak += 1
        d -= timedelta(days=1)
    return ok({'daily': daily, 'topTags': sorted(tags.items(), key=lambda x: -x[1])[:5], 'streak': streak})


async def own(db, mid, uid):
    m = await getd(db, 'mood_logs', mid)
    if not m or m['studentId'] != uid:
        raise AppError(404, 'not_found')
    return m


@router.patch('/mood/{mid}')
async def patch(mid: str, body: MoodPatch, u=ST, db=Depends(get_db)):
    await own(db, mid, u['uid'])
    upd = body.model_dump(exclude_unset=True)
    if 'note' in upd:
        upd['note'] = keys().encrypt(clean(upd['note'])) if upd['note'] else None
    await db.collection('mood_logs').document(mid).update({**upd, 'updatedAt': now()})
    return ok(out(await getd(db, 'mood_logs', mid)))


@router.delete('/mood/{mid}')
async def delete(mid: str, u=ST, db=Depends(get_db)):
    await own(db, mid, u['uid'])
    await db.collection('mood_logs').document(mid).delete()
    return ok({'deleted': True})
