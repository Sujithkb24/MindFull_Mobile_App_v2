from fastapi import APIRouter, BackgroundTasks, Depends
from fastapi.responses import Response

from ..core.blob import blobs
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import current_principal, require_roles, revoke, student
from ..core.utils import now, ok
from ..schemas import DeviceIn, UserPatch
from ..services.erasure import build_export, request_deletion

router = APIRouter(tags=['users'])


@router.patch('/users/me')
async def patch_me(body: UserPatch, p=Depends(current_principal), db=Depends(get_db)):
    upd = body.model_dump(exclude_none=True)
    if upd:
        await db.collection('users').document(p.uid).update({**upd, 'updatedAt': now()})
    return ok({'updated': list(upd)})


@router.post('/users/me/devices', status_code=201)
async def add_device(body: DeviceIn, p=Depends(current_principal), db=Depends(get_db)):
    t = now()
    await db.collection('user_devices').document(body.device_id).set({
        'uid': p.uid, 'fcmToken': body.fcm_token, 'platform': body.platform, 'appVersion': body.app_version, 'lastSeenAt': t, 'createdAt': t}, merge=True)
    return ok({'deviceId': body.device_id})


@router.delete('/users/me/devices/{device_id}')
async def del_device(device_id: str, p=Depends(current_principal), db=Depends(get_db)):
    s = await db.collection('user_devices').document(device_id).get()
    if s.exists and s.to_dict()['uid'] == p.uid:
        await s.reference.delete()
    return ok({'deleted': True})


@router.post('/users/me/export', status_code=202)
async def export(bg: BackgroundTasks, u=Depends(student()), db=Depends(get_db)):
    bg.add_task(build_export, db, u['uid'])
    return ok({'status': 'processing'})


@router.get('/users/me/export/download')
async def export_download(u=Depends(student()), db=Depends(get_db)):
    b = blobs().get(f'exports/{u["uid"]}.json')
    if b is None:
        raise AppError(404, 'not_found')
    return Response(b, media_type='application/json', headers={'Content-Disposition': 'attachment; filename=mindfull-export.json'})


@router.delete('/users/me', status_code=202)
async def delete_me(p=Depends(require_roles('student', 'parent')), db=Depends(get_db)):
    await request_deletion(db, p.uid, revoke)
    return ok({'status': 'deletion_pending', 'graceDays': 7})
