from datetime import timedelta

from .utils import client_var, now, rid_var


async def write_audit(db, actor_id, actor_role, action, student_id=None, outcome='allowed', resource_type=None, resource_id=None):
    ip, ua = client_var.get()
    t = now()
    await db.collection('audit_logs').add({
        'actorId': actor_id, 'actorRole': actor_role, 'action': action, 'targetStudentId': student_id,
        'resourceType': resource_type, 'resourceId': resource_id, 'outcome': outcome,
        'requestId': rid_var.get(), 'ip': ip, 'userAgent': ua, 'at': t, 'expiresAt': t + timedelta(days=365)})
