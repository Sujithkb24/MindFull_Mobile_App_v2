from fastapi import APIRouter, Depends

from ..core.crypto import keys
from ..core.config import settings
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import current_principal, set_role, token_claims
from ..core.store import getd
from ..core.utils import add_years, age_group, age_on, new_alias, now, ok, tz_today
from ..schemas import RegisterProfile

router = APIRouter(tags=['auth'])


@router.post('/auth/register-profile', status_code=201)
async def register_profile(body: RegisterProfile, tok=Depends(token_claims), db=Depends(get_db)):
    if tok.get('role'):
        raise AppError(409, 'conflict', 'Profile already exists')
    uid = tok['uid']
    age = age_on(body.date_of_birth, tz_today(body.timezone))
    if age < settings.min_age:
        raise AppError(422, 'under_min_age')
    minor = age < 18
    t = now()
    status = 'pending_guardian_consent' if minor else 'active'
    alias = new_alias()
    batch = db.batch()
    batch.set(db.collection('users').document(uid), {
        'uid': uid, 'role': 'student', 'email': tok.get('email'), 'phone': tok.get('phone_number'), 'displayName': body.display_name,
        'alias': alias, 'institutionId': settings.institution_id, 'status': status, 'locale': body.locale, 'timezone': body.timezone,
        'lastLoginAt': t, 'createdAt': t, 'updatedAt': t})
    prof = {'uid': uid, 'dateOfBirth': keys().encrypt(body.date_of_birth.isoformat()), 'ageGroup': age_group(age), 'isMinor': minor,
            'guardianRequired': minor, 'gender': body.gender, 'goals': [],
            'preferences': {'contentTypes': [], 'languages': [body.locale], 'chatLanguage': 'auto', 'reminderTime': '21:00', 'notificationsEnabled': True},
            'activityGoals': {'dailySteps': 6000, 'sleepHours': 7.5}, 'onboarding': {'completed': False, 'version': 1},
            'institutionId': settings.institution_id, 'createdAt': t, 'updatedAt': t}
    if minor:
        prof['turns18On'] = add_years(body.date_of_birth, 18).isoformat()
        batch.set(db.collection('guardian_consents').document(uid), {'studentId': uid, 'status': 'pending', 'policyVersion': '2026-11-01', 'updatedAt': t})
    batch.set(db.collection('student_profiles').document(uid), prof)
    batch.set(db.collection('consents').document(uid), {
        'studentId': uid, 'policyVersion': '2026-11-01', 'updatedAt': t,
        'scopes': {k: False for k in ('screening', 'mood', 'activity', 'games', 'chatSummaries', 'assessmentDetails', 'chatMemory', 'parentProgress', 'parentCrisisAlerts')}})
    batch.set(db.collection('student_stats').document(uid), {'studentId': uid, 'gamesPlayed': 0, 'totalPlayMinutes': 0, 'breathingSessions': 0, 'points': 0, 'level': 1,
                                                          'byGame': {}, 'latest': {}, 'currentStreakDays': 0, 'longestStreakDays': 0, 'updatedAt': t})
    await batch.commit()
    await set_role(uid, 'student')
    return ok({'uid': uid, 'role': 'student', 'status': status, 'alias': alias, 'isMinor': minor, 'refreshToken': True})


@router.get('/auth/me')
async def me(p=Depends(current_principal), db=Depends(get_db)):
    u = await getd(db, 'users', p.uid)
    if not u:
        raise AppError(404, 'not_found')
    out = {'user': u, 'role': p.role, 'status': u['status']}
    if p.role == 'student':
        prof = await getd(db, 'student_profiles', p.uid) or {}
        out['onboarding'] = prof.get('onboarding')
        out['isMinor'] = prof.get('isMinor')
        g = await getd(db, 'guardian_consents', p.uid)
        out['guardian'] = {'status': g['status']} if g else None
        cid = prof.get('assignedCounsellorId')
        if cid:
            cp, cu = await getd(db, 'counsellor_profiles', cid) or {}, await getd(db, 'users', cid) or {}
            out['counsellor'] = {'id': cid, 'name': cu.get('displayName'), 'title': cp.get('title'), 'languages': cp.get('languages'), 'specialisations': cp.get('specialisations')}
    elif p.role == 'parent':
        out['profile'] = await getd(db, 'parent_profiles', p.uid)
    else:
        out['profile'] = await getd(db, 'counsellor_profiles', p.uid)
    return ok(out)
