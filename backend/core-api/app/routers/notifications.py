from fastapi import APIRouter, Depends, Query

from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import page
from ..core.security import current_principal
from ..core.store import getd, listd, qry
from ..core.utils import now, ok
from ..schemas import NotifSettings

router = APIRouter(tags=['notifications'])


@router.get('/notifications')
async def list_(unread_only: bool = Query(False, alias='unreadOnly'), limit: int = Query(20, ge=1, le=100), cursor: str | None = None, p=Depends(current_principal), db=Depends(get_db)):
    conds = [('userId', '==', p.uid)] + ([('read', '==', False)] if unread_only else [])
    items, nxt = await page(db, qry(db, 'notifications', *conds).order_by('createdAt', direction='DESCENDING'), 'notifications', limit, cursor)
    return ok(items, nextCursor=nxt)


@router.patch('/notifications/{nid}/read')
async def read(nid: str, p=Depends(current_principal), db=Depends(get_db)):
    n = await getd(db, 'notifications', nid)
    if not n or n['userId'] != p.uid:
        raise AppError(404, 'not_found')
    await db.collection('notifications').document(nid).update({'read': True})
    return ok({'id': nid, 'read': True})


@router.post('/notifications/read-all')
async def read_all(p=Depends(current_principal), db=Depends(get_db)):
    rows = await listd(qry(db, 'notifications', ('userId', '==', p.uid), ('read', '==', False)))
    for i in range(0, len(rows), 400):
        b = db.batch()
        for n in rows[i:i + 400]:
            b.update(db.collection('notifications').document(n['id']), {'read': True})
        await b.commit()
    return ok({'updated': len(rows)})


@router.get('/notifications/settings')
async def get_settings(p=Depends(current_principal), db=Depends(get_db)):
    u = await getd(db, 'users', p.uid) or {}
    return ok(u.get('notificationSettings', {'enabled': True}))


@router.put('/notifications/settings')
async def put_settings(body: NotifSettings, p=Depends(current_principal), db=Depends(get_db)):
    s = body.model_dump(by_alias=True, exclude_none=True)
    await db.collection('users').document(p.uid).update({'notificationSettings': s, 'updatedAt': now()})
    if p.role == 'student':
        upd = {'preferences.notificationsEnabled': body.enabled}
        if body.reminder_time:
            upd['preferences.reminderTime'] = body.reminder_time
        await db.collection('student_profiles').document(p.uid).update(upd)
    return ok(s)
