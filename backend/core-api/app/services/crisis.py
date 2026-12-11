from datetime import timedelta

from ..core.store import getd, listd, qry
from ..core.utils import now
from .appconfig import get_config
from .i18n import tr
from .notifications import notify
from .outbound import send_email


async def support_prompt(db, severity='critical', lang='en'):
    cfg = await get_config(db)
    return {'show': True, 'severity': severity, 'message': tr('support_message', lang),
            'helplines': cfg['helplines'], 'campusEmergency': cfg.get('campusEmergency'), 'offerCounsellingRequest': True}


async def _guardians(db, student_id):
    prof = await getd(db, 'student_profiles', student_id) or {}
    links = [x for x in await listd(qry(db, 'parent_links', ('studentId', '==', student_id), ('status', '==', 'active')))
             if x.get('scopes', {}).get('crisisAlerts', True)]
    if prof.get('isMinor'):
        return links
    cons = await getd(db, 'consents', student_id) or {}
    return links if cons.get('scopes', {}).get('parentCrisisAlerts') else []


async def notify_guardians(db, student_id, cfg):
    sent = 0
    lines = ', '.join(f"{h['name']} {h['number']}" for h in cfg['helplines'])
    campus = cfg.get('campusEmergency', {}).get('phone') or '-'
    for link in await _guardians(db, student_id):
        pp = await getd(db, 'parent_profiles', link['parentId']) or {}
        lang = pp.get('preferredLanguage', 'en')
        await notify(db, link['parentId'], 'parent_crisis', tr('parent_crisis_title', lang),
                     tr('parent_crisis_body', lang, campus=campus, lines=lines), {'deepLink': '/support'}, urgent=True)
        sent += 1
    return sent


async def raise_crisis(db, student_id, source, trigger, severity='critical'):
    for a in await listd(qry(db, 'crisis_alerts', ('studentId', '==', student_id))):
        if a['status'] in ('open', 'acknowledged', 'in_progress'):
            return a['id']
    cfg = await get_config(db)
    links = await listd(qry(db, 'counsellor_links', ('studentId', '==', student_id), ('status', '==', 'active')))
    targets = [x['counsellorId'] for x in links]
    if not targets:
        targets = [x['id'] for x in await listd(qry(db, 'counsellor_profiles', ('onDuty', '==', True)))]
    if not targets:
        targets = [x['id'] for x in await listd(db.collection('counsellor_profiles'))]
    t = now()
    ref = db.collection('crisis_alerts').document()
    await ref.set({'studentId': student_id, 'source': source, 'trigger': trigger, 'severity': severity, 'status': 'open',
                   'notifiedCounsellorIds': targets, 'pool': not links, 'supportShownToStudent': True,
                   'guardiansNotified': False, 'identityRevealedToCounsellor': False, 'createdAt': t, 'updatedAt': t})
    for c in targets:
        await notify(db, c, 'crisis_alert', tr('alert_new_title'), tr('alert_new_body'), {'alertId': ref.id}, urgent=True)
    n = await notify_guardians(db, student_id, cfg)
    if n:
        await ref.update({'guardiansNotified': True, 'guardiansNotifiedAt': now()})
    await db.collection('delayed_tasks').add({
        'type': 'escalate_alert', 'payload': {'alertId': ref.id}, 'dueAt': t + timedelta(minutes=cfg.get('escalationMinutes', 30)),
        'done': False, 'createdAt': t})
    return ref.id


async def escalate_alert(db, alert_id):
    a = await getd(db, 'crisis_alerts', alert_id)
    if not a or a['status'] != 'open':
        return False
    cfg = await get_config(db)
    cs = [x['id'] for x in await listd(db.collection('counsellor_profiles'))]
    for c in cs:
        await notify(db, c, 'crisis_alert', tr('alert_new_title'), tr('alert_escalated'), {'alertId': alert_id}, urgent=True)
    for e in cfg.get('operatorContacts', {}).get('emails', []):
        await send_email(e, 'MindFull crisis alert escalated', alert_id)
    await db.collection('crisis_alerts').document(alert_id).update({'escalatedAt': now(), 'notifiedCounsellorIds': cs, 'updatedAt': now()})
    return True
