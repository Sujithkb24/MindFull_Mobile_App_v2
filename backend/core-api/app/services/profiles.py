from datetime import date

from ..core.crypto import keys
from ..core.store import getd
from ..core.utils import age_on, tz_today


async def get_profile(db, uid, public=True):
    p = await getd(db, 'student_profiles', uid)
    if not p:
        return None
    try:
        dob = date.fromisoformat(keys().decrypt(p['dateOfBirth']))
        p['age'] = age_on(dob, tz_today())
    except Exception:
        p['age'] = None
    if public:
        p.pop('dateOfBirth', None)
    return p
