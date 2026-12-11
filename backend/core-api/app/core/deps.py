import time
from collections import defaultdict, deque
from datetime import timedelta

from fastapi import Depends, Header
from fastapi.encoders import jsonable_encoder

from .errors import AppError
from .security import current_principal
from .utils import now

_hits = defaultdict(deque)


def rate(name, n, per):
    async def dep(p=Depends(current_principal)):
        q, t = _hits[(p.uid, name)], time.monotonic()
        while q and t - q[0] > per:
            q.popleft()
        if len(q) >= n:
            raise AppError(429, 'rate_limited')
        q.append(t)
    return dep


def idem_key(key: str | None = Header(None, alias='Idempotency-Key')):
    return key


async def idem_get(db, uid, key):
    if not key:
        return None
    s = await db.collection('idempotency_keys').document(f'{uid}_{key}').get()
    if not s.exists:
        return None
    x = s.to_dict()
    return x['responseBody'] if x['expiresAt'] > now() else None


async def idem_put(db, uid, key, endpoint, body, status=200):
    if not key:
        return
    t = now()
    await db.collection('idempotency_keys').document(f'{uid}_{key}').set({
        'endpoint': endpoint, 'statusCode': status, 'responseBody': jsonable_encoder(body),
        'createdAt': t, 'expiresAt': t + timedelta(hours=24)})
