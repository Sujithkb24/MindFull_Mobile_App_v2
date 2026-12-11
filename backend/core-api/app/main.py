import logging
import uuid
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .core.config import settings
from .core.errors import envelope, install_handlers
from .core.firebase import get_db, init
from .core.utils import client_var, ok, rid_var
from .routers import (activity, assessments, auth, calls, chat, counselling, counsellor, games, internal, mood, notifications, parents,
                      recommendations, resources, students, users)
from .services.scheduler import start_scheduler
from .services.appconfig import get_config

logging.basicConfig(level=logging.INFO, format='{"t":"%(asctime)s","l":"%(levelname)s","n":"%(name)s","m":"%(message)s"}')
MAX_BODY = 1_000_000


@asynccontextmanager
async def lifespan(app):
    init()
    sched = start_scheduler() if settings.enable_scheduler else None
    yield
    if sched:
        sched.shutdown(wait=False)


app = FastAPI(title='MindFull Core API', version='1.1.0', lifespan=lifespan)
install_handlers(app)
app.add_middleware(CORSMiddleware, allow_origins=[o.strip() for o in settings.allowed_origins.split(',') if o.strip()],
                   allow_methods=['*'], allow_headers=['*'], expose_headers=['X-Request-Id'])


@app.middleware('http')
async def base(request: Request, call_next):
    rid = request.headers.get('X-Request-Id') or uuid.uuid4().hex
    rid_var.set(rid)
    client_var.set((request.client.host if request.client else '', request.headers.get('user-agent', '')[:200]))
    if int(request.headers.get('content-length') or 0) > MAX_BODY:
        return JSONResponse(envelope('payload_too_large', 'Payload too large'), 413, headers={'X-Request-Id': rid})
    resp = await call_next(request)
    resp.headers.update({'X-Request-Id': rid, 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer',
                         'Strict-Transport-Security': 'max-age=31536000; includeSubDomains', 'Cache-Control': 'no-store'})
    return resp


for r in (auth, users, students, parents, assessments, mood, recommendations, resources, chat, games, activity, counselling, counsellor, calls, notifications, internal):
    app.include_router(r.router, prefix='/api/v1')


@app.get('/api/v1/health')
async def health():
    return ok({'status': 'ok'})


@app.get('/api/v1/ready')
async def ready():
    return ok({'status': 'ready'})


@app.get('/api/v1/config/public')
async def public_config(db=Depends(get_db)):
    cfg = await get_config(db)
    data = {'helplines': cfg.get('helplines', [])}
    campus = cfg.get('campusEmergency')
    if campus and (campus.get('name') or campus.get('phone')):
        data['campusEmergency'] = campus
    return ok(data)
