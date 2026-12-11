from datetime import timedelta
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, Query

from ..core.deps import idem_get, idem_key, idem_put
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import page
from ..core.security import student
from ..core.store import listd, qry, getd
from ..core.utils import now, ok
from ..schemas import GameSessionIn

router = APIRouter(tags=['games'])
ST = Depends(student())

GAMES = {
    'calm_balance': {'minSec': 30, 'maxSec': 900, 'levels': ['easy', 'medium', 'hard'], 'targetSec': 120},
    'steady_breath': {'minSec': 60, 'maxSec': 1200, 'patterns': ['4-4-6', '4-7-8', '4-4-4-4'], 'targetSec': 180},
    'focus_garden': {'minSec': 60, 'maxSec': 900, 'levels': ['easy', 'medium'], 'targetSec': 180},
}


def clamp(x, a, b):
    return max(a, min(b, x))


def compute(game, m, dur):
    try:
        if game == 'calm_balance':
            ratio = m['timeInTargetMs'] / (dur * 1000)
            if not 0 <= ratio <= 1.02:
                raise ValueError
            return round(800 * min(ratio, 1) + 200 * (1 - clamp(float(m.get('avgDeviation', 0)), 0, 1)))
        if game == 'steady_breath':
            cyc, tgt, pat = m['cyclesCompleted'], m['cyclesTarget'], str(m['pattern'])
            if pat not in GAMES[game]['patterns'] or tgt <= 0 or not 0 <= cyc <= tgt:
                raise ValueError
            if cyc * sum(int(x) for x in pat.split('-')) > dur + 5:
                raise ValueError
            return round(100 * cyc / tgt)
        rounds, correct, rt = m['rounds'], m['correct'], m['avgReactionMs']
        if rounds <= 0 or not 0 <= correct <= rounds or rt < 100 or rounds * rt / 1000 > dur + 5:
            raise ValueError
        acc = correct / rounds
        return round(700 * acc + 300 * (1 - clamp((rt - 300) / 1700, 0, 1)) * acc)
    except (KeyError, ValueError, TypeError, ZeroDivisionError):
        raise AppError(422, 'implausible_session')


@router.get('/games')
async def catalogue(u=ST):
    return ok([{'gameType': k, **v} for k, v in GAMES.items()])


@router.post('/games/sessions', status_code=201)
async def submit(body: GameSessionIn, key=Depends(idem_key), u=ST, db=Depends(get_db)):
    prev = await idem_get(db, u['uid'], key)
    if prev:
        return prev
    cfg, t = GAMES[body.game_type], now()
    dur = int((body.ended_at - body.started_at).total_seconds())
    if body.started_at.tzinfo is None or body.ended_at.tzinfo is None:
        raise AppError(422, 'timezone_required')
    if not cfg['minSec'] <= dur <= cfg['maxSec'] or body.ended_at > t + timedelta(minutes=2):
        raise AppError(422, 'implausible_session')
    last = await listd(qry(db, 'game_sessions', ('studentId', '==', u['uid'])).order_by('endedAt', direction='DESCENDING').limit(1))
    if last and last[0]['endedAt'] > body.started_at:
        raise AppError(409, 'overlapping_session')
    score = compute(body.game_type, body.metrics, dur)
    st = await getd(db, 'student_stats', u['uid']) or {}
    day = body.ended_at.astimezone(ZoneInfo(u.get('timezone', 'Asia/Kolkata'))).date()
    last_day = st.get('lastActiveDate')
    streak = st.get('currentStreakDays', 0)
    if last_day != day.isoformat():
        streak = streak + 1 if last_day == (day - timedelta(days=1)).isoformat() else 1
    by = st.get('byGame', {})
    g = by.get(body.game_type, {'plays': 0, 'bestScore': 0})
    g = {'plays': g['plays'] + 1, 'bestScore': max(g.get('bestScore', 0), score)}
    points = st.get('points', 0) + score // 10 + (5 if body.completed else 0)
    new = {'gamesPlayed': st.get('gamesPlayed', 0) + 1, 'totalPlayMinutes': st.get('totalPlayMinutes', 0) + dur // 60,
           'breathingSessions': st.get('breathingSessions', 0) + (1 if body.game_type == 'steady_breath' else 0), 'points': points, 'level': 1 + points // 200,
           'currentStreakDays': streak, 'longestStreakDays': max(st.get('longestStreakDays', 0), streak), 'lastActiveDate': day.isoformat(),
           'byGame': {**by, body.game_type: g}, 'updatedAt': t}
    ref = db.collection('game_sessions').document()
    wb = db.batch()
    wb.set(ref, {'studentId': u['uid'], 'gameType': body.game_type, 'startedAt': body.started_at, 'endedAt': body.ended_at, 'durationSec': dur,
                 'completed': body.completed, 'score': score, 'metrics': body.metrics, 'clientVersion': body.client_version, 'idempotencyKey': key, 'createdAt': t})
    wb.set(db.collection('student_stats').document(u['uid']), new, merge=True)
    unlocked = []
    owned = {a['achievementId'] for a in await listd(qry(db, 'student_achievements', ('studentId', '==', u['uid'])))}
    for a in await listd(qry(db, 'achievements', ('active', '==', True))):
        c = a['criteria']
        if a['id'] not in owned and new.get(c['metric'], 0) >= c['value']:
            wb.set(db.collection('student_achievements').document(f'{u["uid"]}_{a["id"]}'), {'studentId': u['uid'], 'achievementId': a['id'], 'unlockedAt': t})
            unlocked.append({'id': a['id'], 'title': a['title'], 'points': a.get('points', 0)})
            new['points'] += a.get('points', 0)
    if unlocked:
        wb.set(db.collection('student_stats').document(u['uid']), {'points': new['points'], 'level': 1 + new['points'] // 200}, merge=True)
    await wb.commit()
    out = ok({'sessionId': ref.id, 'score': score, 'pointsTotal': new['points'], 'level': 1 + new['points'] // 200, 'streakDays': streak, 'newAchievements': unlocked})
    await idem_put(db, u['uid'], key, 'games.submit', out, 201)
    return out


@router.get('/games/sessions')
async def sessions(game_type: str | None = Query(None, alias='gameType'), limit: int = Query(20, ge=1, le=100), cursor: str | None = None, u=ST, db=Depends(get_db)):
    conds = [('studentId', '==', u['uid'])] + ([('gameType', '==', game_type)] if game_type else [])
    items, nxt = await page(db, qry(db, 'game_sessions', *conds).order_by('startedAt', direction='DESCENDING'), 'game_sessions', limit, cursor)
    return ok([{k: v for k, v in i.items() if k != 'idempotencyKey'} for i in items], nextCursor=nxt)


@router.get('/games/stats')
async def stats(u=ST, db=Depends(get_db)):
    return ok(await getd(db, 'student_stats', u['uid']))


@router.get('/achievements')
async def achievements(u=ST, db=Depends(get_db)):
    owned = {a['achievementId']: a['unlockedAt'] for a in await listd(qry(db, 'student_achievements', ('studentId', '==', u['uid'])))}
    return ok([{**a, 'unlocked': a['id'] in owned, 'unlockedAt': owned.get(a['id'])} for a in await listd(qry(db, 'achievements', ('active', '==', True)))])
