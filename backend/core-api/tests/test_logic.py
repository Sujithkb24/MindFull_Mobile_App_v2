import json
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

from app.core.consent import counsellor_view_of_student
from app.core.errors import AppError
from app.core.pagination import mem_page
from app.core.utils import add_years, age_group, age_on
from app.services.assignment import score
from app.services.calls import turn_credentials
from app.services.i18n import tr
from app.services.recommender.ranker import rank
from app.services.recommender.rules import evaluate
from app.services.scoring.engine import score_submission

SEED = Path(__file__).resolve().parents[2] / 'seed'


def inst(name):
    return json.loads((SEED / 'instruments' / f'{name}.json').read_text())


def test_phq9_bands_and_boundaries():
    i = inst('phq9')
    for total, band in [(0, 'minimal'), (4, 'minimal'), (5, 'mild'), (10, 'moderate'), (15, 'moderately_severe'), (20, 'severe'), (27, 'severe')]:
        ans = {f'q{n}': 0 for n in range(1, 10)}
        left = total
        for n in range(1, 10):
            v = min(3, left)
            ans[f'q{n}'] = v
            left -= v
        if ans['q9']:
            ans['q9'], ans['q1'] = 0, min(3, ans['q1'] + ans['q9'])
        r = score_submission(i, ans) if sum(ans.values()) == total else None
        if r:
            assert r.band['key'] == band


def test_phq9_safety_flag():
    ans = {f'q{n}': 0 for n in range(1, 10)}
    ans['q9'] = 1
    r = score_submission(inst('phq9'), ans)
    assert r.flags == ['self_harm_ideation'] and r.severity == 'critical'


def test_scoring_validation():
    with pytest.raises(AppError):
        score_submission(inst('gad7'), {'q1': 1})
    with pytest.raises(AppError):
        score_submission(inst('gad7'), {f'q{n}': 9 for n in range(1, 8)})


def test_subscores():
    r = score_submission(inst('sleep_study_v1'), {f'q{n}': 2 for n in range(1, 9)})
    assert r.total == 16 and r.subscores == {'sleep': 10, 'study': 6}


def test_rules_and_ranker():
    rule = {'when': {'all': [{'field': 'mood.stress7d', 'op': 'gte', 'value': 4}, {'field': 'profile.goals', 'op': 'contains', 'value': 'focus'}], 'any': []}}
    assert evaluate(rule, {'mood.stress7d': 4.5, 'profile.goals': ['focus']})
    assert not evaluate(rule, {'mood.stress7d': 3, 'profile.goals': ['focus']})
    assert not evaluate(rule, {'profile.goals': ['focus']})
    res = [{'id': str(i), 'type': 'video' if i < 5 else 'audio', 'language': 'en', 'tags': ['breathing']} for i in range(8)]
    picked = rank(res, {'breathing': 3}, {'0'}, {'contentTypes': ['video'], 'languages': ['en']})
    assert len([r for _, r in picked if r['type'] == 'video']) <= 2
    assert '0' not in [r['id'] for _, r in picked]


def test_assignment_score_urgent_prefers_slot():
    n = datetime.now(timezone.utc)
    c = {'uid': 'c', 'specialisations': ['sleep'], 'languages': ['en'], 'activeStudentCount': 0, 'pendingAssignments': 0, 'maxActiveStudents': 40, 'earliestSlot': n + timedelta(hours=2)}
    far = {**c, 'earliestSlot': n + timedelta(hours=100)}
    req = {'urgency': 'urgent', 'reasonCategory': 'sleep'}
    st = {'locale': 'en'}
    assert score(c, req, st, n) > score(far, req, st, n)


def test_turn_credentials():
    c = turn_credentials('u1')
    assert c['iceServers'][1]['username'].endswith(':u1') and c['expiresIn'] == 3600


def test_alias_hides_identity():
    u = {'id': 's1', 'alias': 'CalmOtter42', 'displayName': 'Real Name'}
    assert 'displayName' not in counsellor_view_of_student(u, {'identityRevealed': False}, '18-20')
    assert counsellor_view_of_student(u, {'identityRevealed': True})['displayName'] == 'Real Name'
    assert 'displayName' in counsellor_view_of_student(u, {}, None, break_glass=True)


def test_age_helpers():
    from datetime import date
    assert age_on(date(2008, 11, 4), date(2026, 11, 3)) == 17 and age_on(date(2008, 11, 3), date(2026, 11, 3)) == 18
    assert age_group(16) == '15-17' and age_group(19) == '18-20' and age_group(23) == '21-25'
    assert add_years(date(2008, 2, 29), 18) == date(2026, 2, 28)


def test_mem_page_and_i18n():
    items, nxt = mem_page(list(range(25)), 10)
    assert len(items) == 10 and nxt
    items2, nxt2 = mem_page(list(range(25)), 10, nxt)
    assert items2[0] == 10
    assert 'wellbeing' in tr('parent_crisis_body', 'en', campus='x', lines='y').lower() or 'alert' in tr('parent_crisis_body', 'en', campus='x', lines='y').lower()
    assert tr('nudge_body', 'xx') == tr('nudge_body', 'en')


def test_api_surface_without_firebase():
    from fastapi.testclient import TestClient
    from app.main import app
    c = TestClient(app)
    assert c.get('/api/v1/health').json()['data']['status'] == 'ok'
    r = c.get('/api/v1/auth/me')
    assert r.status_code == 401 and r.json()['error']['code'] == 'auth_missing'
    assert c.post('/api/v1/internal/jobs/nudges').status_code == 403


def test_register_profile_accepts_mobile_profile_payload():
    from app.schemas import RegisterProfile

    profile = RegisterProfile.model_validate({
        'displayName': 'Test Student',
        'dateOfBirth': '2008-05-01',
        'locale': 'en',
        'timezone': 'Asia/Kolkata',
    })

    assert profile.display_name == 'Test Student'
    assert profile.date_of_birth.isoformat() == '2008-05-01'


def test_onboarding_accepts_mobile_payload():
    from app.schemas import Onboarding

    onboarding = Onboarding.model_validate({
        'goals': ['focus'],
        'preferences': {
            'contentTypes': ['video', 'exercise'],
            'languages': ['en'],
            'chatLanguage': 'auto',
            'reminderTime': '20:00',
        },
        'activityGoals': {'dailySteps': 6000, 'sleepHours': 7.5},
        'yearOfStudy': 2,
        'residence': 'hostel',
    })

    assert onboarding.preferences.languages == ['en']
    assert onboarding.year_of_study == 2
    assert onboarding.residence == 'hostel'


def test_activity_goals_get_returns_profile_values_or_defaults(monkeypatch):
    from fastapi.testclient import TestClient

    from app.core.firebase import get_db
    from app.main import app
    from app.routers import activity
    from app.schemas import ActivityGoals

    profiles = [
        None,
        {'activityGoals': {'dailySteps': 9000, 'sleepHours': 8.0}},
    ]

    async def get_profile(db, collection, uid):
        assert collection == 'student_profiles'
        assert uid == 'student-1'
        return profiles.pop(0)

    monkeypatch.setattr(activity, 'getd', get_profile)
    app.dependency_overrides[activity.ST.dependency] = lambda: {'uid': 'student-1'}
    app.dependency_overrides[get_db] = lambda: object()
    try:
        with TestClient(app) as client:
            default_response = client.get('/api/v1/activity/goals')
            profile_response = client.get('/api/v1/activity/goals')
    finally:
        app.dependency_overrides.pop(activity.ST.dependency, None)
        app.dependency_overrides.pop(get_db, None)

    assert default_response.status_code == 200
    assert default_response.json()['data'] == ActivityGoals().model_dump(by_alias=True)
    assert profile_response.status_code == 200
    assert profile_response.json()['data'] == {'dailySteps': 9000, 'sleepHours': 8.0}


def test_public_config_endpoint_returns_only_support_data(monkeypatch):
    from fastapi.testclient import TestClient

    from app.core.firebase import get_db
    from app.main import app
    import app.main as main_module

    async def get_config(db):
        return {
            'helplines': [{'name': 'Emergency', 'number': '112'}],
            'campusEmergency': {'name': 'Campus', 'phone': '1234567890'},
            'operatorContacts': {'emails': ['private@example.com']},
        }

    monkeypatch.setattr(main_module, 'get_config', get_config)
    app.dependency_overrides[get_db] = lambda: object()
    try:
        response = TestClient(app).get('/api/v1/config/public')
    finally:
        app.dependency_overrides.pop(get_db, None)

    assert response.status_code == 200
    assert response.json()['data'] == {
        'helplines': [{'name': 'Emergency', 'number': '112'}],
        'campusEmergency': {'name': 'Campus', 'phone': '1234567890'},
    }


def test_health_payload_accepts_sleep_without_steps():
    from datetime import date

    from app.core.utils import now
    from app.routers.activity import build
    from app.schemas import DailyIn

    body = DailyIn.model_validate({
        'sleepTotalMinutes': 420,
        'source': 'health_connect',
    })
    doc = build('student-1', date(2026, 12, 3), body, now())

    assert 'steps' not in doc
    assert doc['sleep']['totalMinutes'] == 420


def test_firestore_array_contains_any_query_operator():
    from google.auth.credentials import AnonymousCredentials
    from google.cloud.firestore_v1.async_client import AsyncClient

    from app.core.store import qry

    db = AsyncClient(project='mindfull-test', credentials=AnonymousCredentials())
    query = qry(db, 'resources', ('tags', 'array_contains_any', ['focus']))

    assert query is not None


@pytest.mark.asyncio
async def test_token_claims_verifies_id_token_without_admin_user_lookup(monkeypatch):
    from types import SimpleNamespace
    from app.core import security

    calls = {}

    def verify_id_token(token, app=None, check_revoked=False, clock_skew_seconds=0):
        calls.update(
            token=token,
            app=app,
            check_revoked=check_revoked,
            clock_skew_seconds=clock_skew_seconds,
        )
        return {'uid': 'test-user'}

    async def run_in_threadpool(func, *args, **kwargs):
        return func(*args, **kwargs)

    monkeypatch.setattr(security.auth, 'verify_id_token', verify_id_token)
    monkeypatch.setattr(security, 'run_in_threadpool', run_in_threadpool)

    claims = await security.token_claims(
        SimpleNamespace(credentials='test-firebase-token')
    )

    assert claims == {'uid': 'test-user'}
    assert calls == {
        'token': 'test-firebase-token',
        'app': None,
        'check_revoked': False,
        'clock_skew_seconds': 0,
    }
