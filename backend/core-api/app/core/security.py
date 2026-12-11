from fastapi import Depends
from fastapi.security import HTTPBearer
from firebase_admin import auth
from pydantic import BaseModel
from starlette.concurrency import run_in_threadpool

from .errors import AppError
from .firebase import get_db
from .store import getd

bearer = HTTPBearer(auto_error=False)


class Principal(BaseModel):
    uid: str
    role: str
    email: str | None = None


async def token_claims(creds=Depends(bearer)) -> dict:
    if creds is None:
        raise AppError(401, 'auth_missing')
    try:
        return await run_in_threadpool(
            auth.verify_id_token, creds.credentials
        )
    except auth.RevokedIdTokenError:
        raise AppError(401, 'auth_revoked')
    except Exception:
        raise AppError(401, 'auth_invalid')


async def current_principal(tok=Depends(token_claims)) -> Principal:
    role = tok.get('role')
    if not role:
        raise AppError(403, 'profile_incomplete')
    return Principal(uid=tok['uid'], role=role, email=tok.get('email'))


def require_roles(*roles):
    async def dep(p: Principal = Depends(current_principal)) -> Principal:
        if p.role not in roles:
            raise AppError(403, 'forbidden_role')
        return p
    return dep


def student(allow_pending=False):
    async def dep(p: Principal = Depends(require_roles('student')), db=Depends(get_db)) -> dict:
        u = await getd(db, 'users', p.uid)
        if not u:
            raise AppError(403, 'profile_incomplete')
        st = u.get('status')
        if st == 'pending_guardian_consent' and not allow_pending:
            raise AppError(403, 'guardian_consent_required')
        if st == 'suspended':
            raise AppError(403, 'account_suspended')
        if st == 'deletion_pending':
            raise AppError(403, 'account_deletion_pending')
        u['uid'] = p.uid
        return u
    return dep


async def set_role(uid, role):
    await run_in_threadpool(auth.set_custom_user_claims, uid, {'role': role})


async def revoke(uid):
    await run_in_threadpool(auth.revoke_refresh_tokens, uid)
