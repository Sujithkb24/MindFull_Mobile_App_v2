import hmac

from fastapi import APIRouter, Depends, Header

from ..core.config import settings
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.utils import ok
from ..services.erasure import build_export
from ..services.jobs import JOBS

router = APIRouter(prefix='/internal', tags=['internal'])


def internal_auth(authorization: str | None = Header(None), x_internal_token: str | None = Header(None)):
    tok = x_internal_token or (authorization or '').removeprefix('Bearer ')
    if not tok or not hmac.compare_digest(tok, settings.internal_token):
        raise AppError(403, 'forbidden_internal')


@router.post('/jobs/export-user', dependencies=[Depends(internal_auth)])
async def export_user(body: dict, db=Depends(get_db)):
    return ok({'path': await build_export(db, body['uid'])})


@router.post('/jobs/{name}', dependencies=[Depends(internal_auth)])
async def run_job(name: str):
    if name not in JOBS:
        raise AppError(404, 'not_found')
    return ok({'job': name, 'result': await JOBS[name]()})
