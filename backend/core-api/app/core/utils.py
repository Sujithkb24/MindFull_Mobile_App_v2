import base64
import hashlib
import json
import random
import re
from contextvars import ContextVar
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

rid_var = ContextVar('rid', default=None)
client_var = ContextVar('client', default=('', ''))
CTL = re.compile(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]')
ADJ = ['Calm', 'Brave', 'Gentle', 'Quiet', 'Bright', 'Steady', 'Kind', 'Sunny', 'Mellow', 'Cosy']
ANI = ['Otter', 'Heron', 'Panda', 'Fox', 'Koala', 'Swan', 'Lynx', 'Robin', 'Dolphin', 'Sparrow']


def now():
    return datetime.now(timezone.utc)


def d(s):
    x = s.to_dict() or {}
    x['id'] = s.id
    return x


def ok(data, **meta):
    m = {'requestId': rid_var.get()}
    m.update({k: v for k, v in meta.items() if v is not None})
    return {'data': data, 'meta': m}


def clean(t, n=500):
    return CTL.sub('', t or '').strip()[:n]


def sha(s):
    return hashlib.sha256(s.encode()).hexdigest()


def new_alias():
    return f'{random.choice(ADJ)}{random.choice(ANI)}{random.randint(10, 99)}'


def add_years(dt, n):
    try:
        return dt.replace(year=dt.year + n)
    except ValueError:
        return dt.replace(year=dt.year + n, day=28)


def age_on(dob, today):
    return today.year - dob.year - ((today.month, today.day) < (dob.month, dob.day))


def age_group(age):
    return '15-17' if age < 18 else '18-20' if age < 21 else '21-25'


def tz_today(tz='Asia/Kolkata'):
    return datetime.now(ZoneInfo(tz)).date()


def local_day(dt, tz='Asia/Kolkata'):
    return dt.astimezone(ZoneInfo(tz)).date()


def enc_cursor(v):
    return base64.urlsafe_b64encode(json.dumps(v).encode()).decode()


def dec_cursor(c):
    try:
        return json.loads(base64.urlsafe_b64decode(c.encode()))
    except Exception:
        return None


def chunks(lst, n):
    return [lst[i:i + n] for i in range(0, len(lst), n)]
