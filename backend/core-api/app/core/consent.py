from .audit import write_audit
from .errors import AppError
from .store import getd, listd, qry


async def authorize_student_access(db, c, student_id, scope=None):
    link = await getd(db, 'counsellor_links', f'{student_id}_{c.uid}')
    if not link or link.get('status') != 'active':
        await write_audit(db, c.uid, c.role, f'read:{scope or "link"}', student_id, 'denied')
        raise AppError(403, 'not_linked')
    if scope:
        cons = await getd(db, 'consents', student_id) or {}
        if not cons.get('scopes', {}).get(scope, False):
            await write_audit(db, c.uid, c.role, f'read:{scope}', student_id, 'denied')
            raise AppError(403, 'consent_not_granted', details={'scope': scope})
    await write_audit(db, c.uid, c.role, f'read:{scope or "link"}', student_id)
    return link


def counsellor_view_of_student(user, link, age_group=None, break_glass=False):
    v = {'studentId': user['id'], 'alias': user.get('alias'), 'ageGroup': age_group}
    if link.get('identityRevealed') or break_glass:
        v['displayName'] = user.get('displayName')
    return v


async def student_card(db, student_id, link=None, break_glass=False):
    u = await getd(db, 'users', student_id)
    if not u:
        return {'studentId': student_id, 'alias': None}
    p = await getd(db, 'student_profiles', student_id) or {}
    return counsellor_view_of_student(u, link or {}, p.get('ageGroup'), break_glass)


async def handles_open_alert(db, counsellor_id, student_id):
    al = await listd(qry(db, 'crisis_alerts', ('studentId', '==', student_id)))
    return any(a.get('status') in ('acknowledged', 'in_progress') and a.get('assignedTo') == counsellor_id for a in al)
