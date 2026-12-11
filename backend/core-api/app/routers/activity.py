from datetime import date as Date, timedelta

from fastapi import APIRouter, Depends, Query

from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import student
from ..core.store import getd, listd, qry
from ..core.utils import now, ok, tz_today
from ..schemas import ActivityGoals, DailyBatch, DailyIn, Goals

router = APIRouter(tags=['activity'])
ST = Depends(student())


def build(uid, day, b, t):
    doc = {'studentId': uid, 'date': day.isoformat(), 'activeMinutes': b.active_minutes, 'distanceMeters': b.distance_meters,
           'source': b.source, 'syncedAt': t, 'updatedAt': t}
    if b.steps is not None:
        doc['steps'] = b.steps
    if b.sleep_total_minutes is not None:
        if b.sleep_start_at and b.sleep_end_at and b.sleep_end_at <= b.sleep_start_at:
            raise AppError(422, 'invalid_sleep_window')
        doc['sleep'] = {'totalMinutes': b.sleep_total_minutes, 'startAt': b.sleep_start_at, 'endAt': b.sleep_end_at, 'stages': b.sleep_stages}
    return doc


async def upsert(db, uid, tz, day, b):
    if day > tz_today(tz) + timedelta(days=1):
        raise AppError(422, 'date_in_future')
    if b.steps is None and b.sleep_total_minutes is None:
        raise AppError(422, 'activity_data_required')
    return build(uid, day, b, now())


@router.put('/activity/daily/{day}')
async def put_day(day: Date, body: DailyIn, u=ST, db=Depends(get_db)):
    doc = await upsert(db, u['uid'], u.get('timezone', 'Asia/Kolkata'), day, body)
    await db.collection('health_daily').document(f'{u["uid"]}_{day.isoformat()}').set({**doc, 'createdAt': now()}, merge=True)
    return ok(doc)


@router.post('/activity/daily/batch')
async def put_batch(body: DailyBatch, u=ST, db=Depends(get_db)):
    wb = db.batch()
    for x in body.days:
        doc = await upsert(db, u['uid'], u.get('timezone', 'Asia/Kolkata'), x.date, x)
        wb.set(db.collection('health_daily').document(f'{u["uid"]}_{x.date.isoformat()}'), {**doc, 'createdAt': now()}, merge=True)
    await wb.commit()
    return ok({'upserted': len(body.days)})


@router.get('/activity/daily')
async def get_days(frm: Date = Query(alias='from'), to: Date | None = None, u=ST, db=Depends(get_db)):
    rows = [x for x in await listd(qry(db, 'health_daily', ('studentId', '==', u['uid']))) if frm.isoformat() <= x['date'] <= (to or Date.max).isoformat()]
    rows.sort(key=lambda x: x['date'], reverse=True)
    return ok(rows[:366])


@router.get('/activity/summary')
async def summary(range: str = Query('week', pattern='^(week|month)$'), u=ST, db=Depends(get_db)):
    n = 7 if range == 'week' else 30
    since = (tz_today(u.get('timezone', 'Asia/Kolkata')) - timedelta(days=n - 1)).isoformat()
    rows = [x for x in await listd(qry(db, 'health_daily', ('studentId', '==', u['uid']))) if x['date'] >= since]
    step_rows = [x for x in rows if x.get('steps') is not None]
    g = (await getd(db, 'student_profiles', u['uid']) or {}).get('activityGoals', {'dailySteps': 6000, 'sleepHours': 7.5})
    sl = [x['sleep']['totalMinutes'] for x in rows if x.get('sleep')]
    return ok({'range': range, 'days': len(rows), 'avgSteps': round(sum(x['steps'] for x in step_rows) / len(step_rows)) if step_rows else None,
               'avgSleepHours': round(sum(sl) / len(sl) / 60, 2) if sl else None,
               'stepGoalDays': len([x for x in step_rows if x['steps'] >= g['dailySteps']]), 'sleepGoalDays': len([m for m in sl if m >= g['sleepHours'] * 60]), 'goals': g})


@router.get('/activity/goals')
async def get_goals(u=ST, db=Depends(get_db)):
    profile = await getd(db, 'student_profiles', u['uid']) or {}
    goals = profile.get('activityGoals', ActivityGoals().model_dump(by_alias=True))
    return ok(goals)


@router.put('/activity/goals')
async def goals(body: Goals, u=ST, db=Depends(get_db)):
    await db.collection('student_profiles').document(u['uid']).update({'activityGoals': body.model_dump(by_alias=True), 'updatedAt': now()})
    return ok(body.model_dump(by_alias=True))


@router.get('/activity/insights')
async def insights(u=ST, db=Depends(get_db)):
    rows = [x for x in await listd(qry(db, 'insights', ('studentId', '==', u['uid']))) if not x['dismissed'] and x['expiresAt'] > now()]
    rows.sort(key=lambda x: x['createdAt'], reverse=True)
    return ok(rows)


@router.patch('/activity/insights/{iid}')
async def dismiss(iid: str, u=ST, db=Depends(get_db)):
    x = await getd(db, 'insights', iid)
    if not x or x['studentId'] != u['uid']:
        raise AppError(404, 'not_found')
    await db.collection('insights').document(iid).update({'dismissed': True})
    return ok({'id': iid, 'dismissed': True})
