import time

from ..core.store import getd

DEFAULT = {
    'policyVersion': '2026-11-01',
    'helplines': [{'name': 'Tele-MANAS', 'number': '14416', 'hours': '24x7'},
                  {'name': 'KIRAN', 'number': '1800-599-0019', 'hours': '24x7'},
                  {'name': 'Emergency services', 'number': '112'}],
    'campusEmergency': {'name': '', 'phone': ''}, 'operatorContacts': {'emails': [], 'phones': []},
    'guardianInviteTtlHours': 72, 'escalationMinutes': 30,
    'retentionDays': {'chatMessages': 180, 'notifications': 90, 'auditLogs': 365, 'chatEpisodes': 365},
    'rag': {'minScore': 0.35, 'topK': 5, 'hybridAlpha': 0.6, 'generation': True, 'webSearch': False, 'webThreshold': 0.5, 'memoryEnabled': True,
            'hybridAlphaByLang': {'en': 0.6, 'hi': 0.65, 'kn': 0.75}, 'enabledLanguages': ['en', 'hi']},
    'parentTrend': {'improvingDelta': 0.3, 'needsSupportMax': 2.5, 'minLogs': 3},
    'featureFlags': {'videoCalls': True, 'healthSync': True},
}
_c = {'at': 0, 'v': None}


async def get_config(db, fresh=False):
    if not fresh and _c['v'] and time.monotonic() - _c['at'] < 60:
        return _c['v']
    x = await getd(db, 'app_config', 'global') or {}
    v = {**DEFAULT, **x}
    _c.update(at=time.monotonic(), v=v)
    return v
