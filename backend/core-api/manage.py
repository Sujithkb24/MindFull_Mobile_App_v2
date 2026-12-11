import asyncio
import csv
import hashlib
import json
import shutil
from datetime import datetime, timezone
from pathlib import Path

import firebase_admin
import httpx
import typer
from firebase_admin import auth
from google.cloud import firestore

from app.core.config import settings

app = typer.Typer(no_args_is_help=True)
groups = {n: typer.Typer(no_args_is_help=True) for n in ('seed', 'counsellor', 'users', 'instrument', 'resources', 'rules', 'kb', 'audit', 'alerts')}
for n, g in groups.items():
    app.add_typer(g, name=n)
SEED = Path(settings.seed_dir)
_db = None


def db():
    global _db
    if _db is None:
        if not firebase_admin._apps:
            firebase_admin.initialize_app(options={'projectId': settings.firebase_project_id})
        _db = firestore.Client(project=settings.firebase_project_id)
    return _db


def now():
    return datetime.now(timezone.utc)


def audit(action, **extra):
    t = now()
    db().collection('audit_logs').add({'actorId': 'operator', 'actorRole': 'operator', 'action': action, 'outcome': 'allowed', 'at': t,
                                       'expiresAt': t.replace(year=t.year + 1), **extra})


def rag(path, payload=None, method='POST'):
    r = httpx.request(method, f'{settings.rag_service_url}/internal/rag/{path}', json=payload, headers={'X-Internal-Token': settings.rag_token}, timeout=600)
    r.raise_for_status()
    return r.json()


def load_json(p):
    return json.loads(Path(p).read_text(encoding='utf-8'))


def put_all(coll, items, key):
    n = 0
    for x in items:
        t = now()
        db().collection(coll).document(x[key]).set({**{k: v for k, v in x.items() if k != 'id'}, 'updatedAt': t, 'createdAt': t}, merge=True)
        n += 1
    return n


@groups['seed'].command('all')
def seed_all():
    n = {}
    n['instruments'] = put_all('assessment_instruments', [load_json(f) for f in sorted((SEED / 'instruments').glob('*.json'))], 'instrumentId')
    n['achievements'] = put_all('achievements', load_json(SEED / 'achievements.json'), 'id')
    n['resources'] = put_all('resources', load_json(SEED / 'resources.json'), 'id')
    n['rules'] = put_all('recommendation_rules', load_json(SEED / 'rules.json'), 'id')
    db().collection('app_config').document('global').set(load_json(SEED / 'app_config.json'), merge=True)
    audit('cli:seed all')
    typer.echo(json.dumps(n))


@groups['counsellor'].command('create')
def counsellor_create(email: str, name: str, title: str = 'Counsellor', languages: str = 'en', specialisations: str = 'academic_stress,anxiety,sleep',
                      on_duty: bool = False, password: str = typer.Option(None, help='Local/dev only; otherwise a setup link is printed')):
    u = auth.create_user(email=email, display_name=name, email_verified=False, **({'password': password} if password else {}))
    auth.set_custom_user_claims(u.uid, {'role': 'counsellor'})
    t = now()
    db().collection('users').document(u.uid).set({'uid': u.uid, 'role': 'counsellor', 'email': email, 'displayName': name, 'institutionId': settings.institution_id,
                                                  'status': 'active', 'locale': 'en', 'timezone': 'Asia/Kolkata', 'createdAt': t, 'updatedAt': t})
    db().collection('counsellor_profiles').document(u.uid).set({
        'uid': u.uid, 'title': title, 'qualifications': [], 'specialisations': specialisations.split(','), 'languages': languages.split(','), 'bio': '',
        'acceptingNewStudents': True, 'onDuty': on_duty, 'maxActiveStudents': 40, 'activeStudentCount': 0, 'pendingAssignments': 0,
        'timezone': 'Asia/Kolkata', 'createdAt': t, 'updatedAt': t})
    audit('cli:counsellor create', resourceId=u.uid)
    typer.echo(f'uid={u.uid}')
    if not password:
        typer.echo(auth.generate_password_reset_link(email))


@groups['counsellor'].command('list')
def counsellor_list():
    for s in db().collection('counsellor_profiles').stream():
        x = s.to_dict()
        typer.echo(f'{s.id} {x.get("title")} onDuty={x.get("onDuty")} accepting={x.get("acceptingNewStudents")} active={x.get("activeStudentCount")}')


@groups['counsellor'].command('suspend')
def counsellor_suspend(uid: str, undo: bool = False, on_duty: bool = None):
    ref = db().collection('counsellor_profiles').document(uid)
    upd = {'acceptingNewStudents': undo, 'updatedAt': now()}
    if on_duty is not None:
        upd['onDuty'] = on_duty
    if not undo:
        upd['onDuty'] = False
    ref.update(upd)
    db().collection('users').document(uid).update({'status': 'active' if undo else 'suspended'})
    auth.update_user(uid, disabled=not undo)
    if not undo:
        auth.revoke_refresh_tokens(uid)
    audit('cli:counsellor suspend', resourceId=uid)


@groups['users'].command('suspend')
def users_suspend(uid: str, undo: bool = False):
    db().collection('users').document(uid).update({'status': 'active' if undo else 'suspended', 'updatedAt': now()})
    if not undo:
        auth.revoke_refresh_tokens(uid)
    audit('cli:users suspend', targetStudentId=uid)


@groups['users'].command('delete')
def users_delete(uid: str, yes: bool = typer.Option(False, '--yes')):
    if not yes:
        raise typer.Exit('pass --yes to erase')
    from app.services.erasure import erase_user
    from app.core import firebase as fb
    fb._db = None
    asyncio.run(erase_user(fb.get_db(), uid))
    audit('cli:users delete', targetStudentId='erased')


@groups['instrument'].command('add')
def instrument_add(file: Path):
    x = load_json(file)
    cur = db().collection('assessment_instruments').document(x['instrumentId']).get()
    if cur.exists:
        x['version'] = cur.to_dict().get('version', 0) + 1
    put_all('assessment_instruments', [x], 'instrumentId')
    audit('cli:instrument add', resourceId=x['instrumentId'])
    typer.echo(f'{x["instrumentId"]} v{x["version"]}')


@groups['resources'].command('import')
def resources_import(file: Path):
    rows = load_json(file) if file.suffix == '.json' else list(csv.DictReader(open(file, encoding='utf-8')))
    items = []
    for r in rows:
        for k in ('categories', 'tags'):
            if isinstance(r.get(k), str):
                r[k] = [v.strip() for v in r[k].split('|') if v.strip()]
        r.setdefault('active', True)
        r['active'] = r['active'] in (True, 'true', 'True', '1')
        r.setdefault('audience', 'student')
        if r.get('durationMin') not in (None, ''):
            r['durationMin'] = int(r['durationMin'])
        elif 'durationMin' in r:
            r['durationMin'] = None
        items.append(r)
    typer.echo(put_all('resources', items, 'id'))
    audit('cli:resources import')


@groups['rules'].command('import')
def rules_import(file: Path):
    typer.echo(put_all('recommendation_rules', load_json(file), 'id'))
    audit('cli:rules import')


@groups['rules'].command('test')
def rules_test(profile: Path):
    from app.services.recommender.rules import evaluate
    feats = load_json(profile)
    for s in db().collection('recommendation_rules').where('active', '==', True).stream():
        r = s.to_dict()
        typer.echo(f'{"FIRE" if evaluate(r, feats) else "skip"} {s.id} {r["name"]}')


@groups['kb'].command('add')
def kb_add(file: Path, lang: str = 'en', topic: str = 'general', source: str = 'original', licence: str = 'original', reviewed_by: str = typer.Option('', help='Required before ingest')):
    meta = {}
    if file.suffix == '.md':
        txt = file.read_text(encoding='utf-8')
        if txt.startswith('---'):
            for line in txt.split('---')[1].strip().splitlines():
                if ':' in line:
                    k, v = line.split(':', 1)
                    meta[k.strip()] = v.strip()
    doc_id = meta.get('id') or file.stem
    lang, topic = meta.get('language', lang), meta.get('topic', topic)
    reviewed_by = reviewed_by or meta.get('reviewedBy', '')
    dest = Path(settings.data_dir) / 'kb' / 'raw' / f'{doc_id}{file.suffix}'
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(file, dest)
    t = now()
    db().collection('kb_documents').document(doc_id).set({
        'title': meta.get('title', doc_id), 'source': meta.get('source', source), 'licence': meta.get('licence', licence), 'topic': topic, 'language': lang,
        'translationOf': None if meta.get('translationOf') in (None, 'null') else meta['translationOf'], 'storagePath': f'kb/raw/{doc_id}{file.suffix}',
        'contentHash': hashlib.sha256(dest.read_bytes()).hexdigest(), 'status': 'uploaded', 'active': True, 'reviewedBy': reviewed_by,
        'reviewedAt': meta.get('reviewedAt'), 'uploadedBy': 'operator', 'createdAt': t, 'updatedAt': t}, merge=True)
    audit('cli:kb add', resourceId=doc_id)
    typer.echo(doc_id)


@groups['kb'].command('ingest')
def kb_ingest(doc_id: str):
    typer.echo(json.dumps(rag('ingest', {'docId': doc_id})))


@groups['kb'].command('build-index')
def kb_build():
    typer.echo(json.dumps(rag('reindex', {})))


@groups['kb'].command('activate')
def kb_activate(version: str):
    typer.echo(json.dumps(rag('activate', {'version': version})))
    audit('cli:kb activate', resourceId=version)


@groups['kb'].command('rollback')
def kb_rollback():
    rows = [(s.id, s.to_dict()) for s in db().collection('kb_index_versions').stream()]
    prev = sorted([(i, x) for i, x in rows if x.get('status') == 'retired' and x.get('activatedAt')], key=lambda r: r[1]['activatedAt'], reverse=True)
    if not prev:
        raise typer.Exit('no previous version')
    typer.echo(json.dumps(rag('activate', {'version': prev[0][0]})))
    audit('cli:kb rollback', resourceId=prev[0][0])


@groups['kb'].command('test-query')
def kb_test(text: str, lang: str = 'auto'):
    cfg = {**load_json(SEED / 'app_config.json')['rag']}
    typer.echo(json.dumps(rag('query', {'text': text, 'history': [], 'language': lang, 'config': cfg, 'helplines': []}), ensure_ascii=False, indent=1))


@groups['kb'].command('eval')
def kb_eval():
    typer.echo(json.dumps(rag('eval', {}), ensure_ascii=False, indent=1))


@groups['audit'].command('search')
def audit_search(student: str = None, actor: str = None, since: str = None):
    q = db().collection('audit_logs')
    if student:
        q = q.where('targetStudentId', '==', student)
    if actor:
        q = q.where('actorId', '==', actor)
    for s in q.limit(200).stream():
        x = s.to_dict()
        if since and x['at'].isoformat() < since:
            continue
        typer.echo(f'{x["at"].isoformat()} {x["actorRole"]}:{x["actorId"]} {x["action"]} {x.get("targetStudentId")} {x["outcome"]}')


@groups['alerts'].command('list')
def alerts_list():
    for s in db().collection('crisis_alerts').stream():
        x = s.to_dict()
        if x['status'] in ('open', 'acknowledged', 'in_progress'):
            typer.echo(f'{s.id} {x["severity"]} {x["status"]} {x["source"]} {x["createdAt"].isoformat()}')


if __name__ == '__main__':
    app()
