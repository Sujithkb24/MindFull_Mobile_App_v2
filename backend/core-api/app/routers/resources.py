from fastapi import APIRouter, Depends, Query

from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import mem_page
from ..core.security import current_principal
from ..core.store import getd, listd, qry
from ..core.utils import ok

router = APIRouter(tags=['resources'])


@router.get('/resources')
async def browse(category: str | None = None, type: str | None = None, tag: str | None = None, language: str | None = None, audience: str = 'student',
                 limit: int = Query(20, ge=1, le=100), cursor: str | None = None, p=Depends(current_principal), db=Depends(get_db)):
    if p.role == 'parent':
        audience = 'parent'
    elif audience == 'parent':
        raise AppError(403, 'forbidden_role')
    rows = await listd(qry(db, 'resources', ('active', '==', True)))
    rows = [r for r in rows if r.get('audience', 'student') == audience and (not category or category in r['categories']) and (not type or r['type'] == type)
            and (not tag or tag in r['tags']) and (not language or r['language'] == language)]
    rows.sort(key=lambda r: r['title'])
    items, nxt = mem_page(rows, limit, cursor)
    return ok(items, nextCursor=nxt)


@router.get('/resources/{rid}')
async def one(rid: str, p=Depends(current_principal), db=Depends(get_db)):
    r = await getd(db, 'resources', rid)
    if not r or not r.get('active'):
        raise AppError(404, 'not_found')
    if r.get('audience', 'student') == 'parent' and p.role == 'student' or (p.role == 'parent' and r.get('audience', 'student') != 'parent'):
        raise AppError(403, 'forbidden_role')
    return ok(r)
