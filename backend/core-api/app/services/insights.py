import statistics
from datetime import timedelta

from ..core.store import getd, listd, qry
from ..core.utils import now, tz_today
from .i18n import tr


async def daily_insights(db, uid, day=None):
    user = await getd(db, 'users', uid) or {}
    lang, tz = user.get('locale', 'en'), user.get('timezone', 'Asia/Kolkata')
    day = day or (tz_today(tz) - timedelta(days=1)).isoformat()
    prof = await getd(db, 'student_profiles', uid) or {}
    goals = prof.get('activityGoals', {'dailySteps': 6000, 'sleepHours': 7.5})
    h = await getd(db, 'health_daily', f'{uid}_{day}')
    out = []
    if h:
        if h.get('steps', 0) < goals['dailySteps']:
            out.append(('steps_below_goal', 'suggestion', tr('insight_steps_below_goal', lang), ['activity']))
        s = h.get('sleep')
        if s and s['totalMinutes'] / 60 < goals['sleepHours'] - 1.5:
            out.append(('sleep_short', 'suggestion', tr('insight_sleep_short', lang), ['sleep_hygiene']))
    since = (tz_today(tz) - timedelta(days=7)).isoformat()
    sl = [x['sleep'] for x in await listd(qry(db, 'health_daily', ('studentId', '==', uid))) if x['date'] >= since and x.get('sleep') and x['sleep'].get('startAt')]
    if len(sl) >= 4:
        m = [(s['startAt'].hour * 60 + s['startAt'].minute) for s in sl]
        m = [x if x > 720 else x + 1440 for x in m]
        if statistics.pstdev(m) > 90:
            out.append(('sleep_irregular', 'suggestion', tr('insight_sleep_irregular', lang), ['sleep_hygiene']))
    st = await getd(db, 'student_stats', uid) or {}
    if st.get('currentStreakDays') in (3, 7, 14, 30):
        out.append(('streak_celebrate', 'info', tr('insight_streak_celebrate', lang, n=st['currentStreakDays']), []))
    t = now()
    for key, sev, msg, tags in out:
        await db.collection('insights').document(f'{uid}_{day}_{key}').set({
            'studentId': uid, 'date': day, 'ruleKey': key, 'severity': sev, 'message': msg, 'linkedTags': tags,
            'dismissed': False, 'createdAt': t, 'expiresAt': t + timedelta(days=14)})
    return len(out)
