import statistics
from datetime import timedelta

from ...core.store import getd, listd, qry
from ...core.utils import now, tz_today

GOAL_TAGS = {'reduce_stress': ['breathing', 'exam_stress'], 'sleep_better': ['sleep_hygiene'], 'focus': ['study_breaks', 'focus'],
             'mindfulness': ['mindfulness'], 'stay_active': ['activity']}


def slope(vals):
    n = len(vals)
    if n < 3:
        return 0.0
    xm, ym = (n - 1) / 2, sum(vals) / n
    den = sum((i - xm) ** 2 for i in range(n))
    return sum((i - xm) * (v - ym) for i, v in enumerate(vals)) / den


def avg(x):
    return sum(x) / len(x) if x else None


async def build_features(db, uid):
    prof = await getd(db, 'student_profiles', uid) or {}
    pref = prof.get('preferences', {})
    f = {'profile.goals': prof.get('goals', []), 'profile.contentTypes': pref.get('contentTypes', []),
         'profile.languages': pref.get('languages', ['en'])}
    stats = await getd(db, 'student_stats', uid) or {}
    for k, v in stats.get('latest', {}).items():
        key = 'phq9' if k in ('phq9', 'phq_a') else 'gad7' if k == 'gad7' else 'sleep' if k.startswith('sleep') else k
        f[f'{key}.band'] = v.get('band')
        f[f'{key}.score'] = v.get('score')
    f['streak.days'] = stats.get('currentStreakDays', 0)
    today = tz_today()
    since = (today - timedelta(days=14)).isoformat()
    logs = [x for x in await listd(qry(db, 'mood_logs', ('studentId', '==', uid))) if x['date'] >= since]
    by = {}
    for x in logs:
        by.setdefault(x['date'], []).append(x)
    days = sorted(by)
    m_avg = [avg([x['mood'] for x in by[k]]) for k in days]
    f['mood.trend'] = slope(m_avg)
    w = (today - timedelta(days=7)).isoformat()
    r7 = [x for k in days if k >= w for x in by[k]]
    if r7:
        f['mood.avg7d'] = avg([x['mood'] for x in r7])
        st = [x['stress'] for x in r7 if x.get('stress')]
        if st:
            f['mood.stress7d'] = avg(st)
    hd = [x for x in await listd(qry(db, 'health_daily', ('studentId', '==', uid))) if x['date'] >= w]
    sl = [x['sleep'] for x in hd if x.get('sleep')]
    if sl:
        f['sleep.avgHours7d'] = avg([s['totalMinutes'] for s in sl]) / 60
        mins = [s['startAt'].hour * 60 + s['startAt'].minute for s in sl if s.get('startAt')]
        mins = [m if m > 720 else m + 1440 for m in mins]
        if len(mins) >= 3:
            f['sleep.irregularity'] = statistics.pstdev(mins)
    steps = [x['steps'] for x in hd if x.get('steps') is not None]
    if steps:
        f['steps.avg7d'] = avg(steps)
    f['steps.goal'] = prof.get('activityGoals', {}).get('dailySteps', 6000)
    t0 = now() - timedelta(days=7)
    f['games.breathing7d'] = len([x for x in await listd(qry(db, 'game_sessions', ('studentId', '==', uid), ('gameType', '==', 'steady_breath'))) if x['startedAt'] >= t0])
    return f
