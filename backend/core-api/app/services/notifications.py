import logging
from datetime import timedelta
from zoneinfo import ZoneInfo

from firebase_admin import messaging
from starlette.concurrency import run_in_threadpool

from ..core.store import getd, listd, qry
from ..core.utils import now
from .i18n import tr

log = logging.getLogger('mindfull.notify')


def in_quiet(tz, t=None):
    h = (t or now()).astimezone(ZoneInfo(tz or 'Asia/Kolkata')).hour
    return h >= 22 or h < 7


def _push(tokens, title, body, data):
    if not tokens:
        return []
    r = messaging.send_each_for_multicast(messaging.MulticastMessage(
        tokens=tokens, notification=messaging.Notification(title=title, body=body), data=data))
    return [i for i, x in enumerate(r.responses) if x.exception and isinstance(x.exception, messaging.UnregisteredError)]


async def notify(db, user_id, type_, title, body, data=None, urgent=False, ttl_days=90):
    data = data or {}
    ref = db.collection('notifications').document()
    t = now()
    await ref.set({'userId': user_id, 'type': type_, 'title': title, 'body': body, 'data': data, 'read': False,
                   'createdAt': t, 'expiresAt': t + timedelta(days=ttl_days)})
    u = await getd(db, 'users', user_id) or {}
    ns = u.get('notificationSettings', {})
    if not urgent and (in_quiet(u.get('timezone')) or ns.get('enabled') is False):
        return ref.id
    devs = await listd(qry(db, 'user_devices', ('uid', '==', user_id)))
    tokens = [x['fcmToken'] for x in devs]
    try:
        bad = await run_in_threadpool(_push, tokens, 'MindFull', tr('generic_body', u.get('locale', 'en')),
                                      {'notificationId': ref.id, **{k: str(v) for k, v in data.items() if isinstance(v, (str, int))}})
        for i in bad:
            await db.collection('user_devices').document(devs[i]['id']).delete()
    except Exception as e:
        log.warning('push skipped: %s', e)
    return ref.id
