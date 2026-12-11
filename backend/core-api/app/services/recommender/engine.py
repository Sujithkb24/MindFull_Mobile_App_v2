import uuid
from datetime import timedelta

from ...core.store import getd, listd, qry
from ...core.utils import chunks, now
from .features import GOAL_TAGS, build_features
from .llm_ranker import rank_with_gemini
from .ranker import rank
from .rules import evaluate


async def generate(db, uid, batch_id=None):
    batch_id = batch_id or uuid.uuid4().hex
    user = await getd(db, 'users', uid) or {}
    lang = user.get('locale', 'en')
    prof = await getd(db, 'student_profiles', uid) or {}
    feats = await build_features(db, uid)
    rules = [r for r in await listd(qry(db, 'recommendation_rules', ('active', '==', True)))]
    rules.sort(key=lambda r: -r.get('priority', 0))
    t = now()
    weights, rule_ids, reasons = {}, {}, {}
    for r in rules:
        cd = await getd(db, 'rule_fires', f'{uid}_{r["id"]}')
        if cd and cd['lastFiredAt'] > t - timedelta(days=r.get('cooldownDays', 0)):
            continue
        if not evaluate(r, feats):
            continue
        await db.collection('rule_fires').document(f'{uid}_{r["id"]}').set({'studentId': uid, 'ruleId': r['id'], 'lastFiredAt': t})
        rt = r['then'].get('reasons', {})
        for tg in r['then']['tags']:
            weights[tg['tag']] = weights.get(tg['tag'], 0) + tg['weight']
            rule_ids.setdefault(tg['tag'], []).append(r['id'])
            reasons.setdefault(tg['tag'], rt.get(lang) or rt.get('en') or r['name'])
    if not weights:
        for g in prof.get('goals', []):
            for tg in GOAL_TAGS.get(g, []):
                weights[tg] = weights.get(tg, 0) + 2
                rule_ids.setdefault(tg, []).append('goals_fallback')
                reasons.setdefault(tg, 'Based on the goals you chose')
    if not weights:
        weights = {'mindfulness': 1, 'breathing': 1}
    found = {}
    for grp in chunks(list(weights), 30):
        q = qry(db, 'resources', ('active', '==', True), ('tags', 'array_contains_any', grp))
        for r in await listd(q):
            if r.get('audience', 'student') == 'student':
                found[r['id']] = r
    old = await listd(qry(db, 'recommendations', ('studentId', '==', uid)))
    seen = {x['resourceId'] for x in old if x['status'] in ('viewed', 'completed', 'dismissed')}
    prefs = prof.get('preferences', {})
    candidates = list(found.values())
    ai_picked = await rank_with_gemini(candidates, feats, prof, lang)
    if ai_picked:
        picked = [(s, r, reason) for s, r, reason in ai_picked if r['id'] not in seen]
        source = 'gemini'
    else:
        picked = [(s, r, None) for s, r in rank(candidates, weights, seen, prefs)]
        source = 'rules'
    wb = db.batch()
    for x in old:
        if x['status'] == 'new':
            wb.update(db.collection('recommendations').document(x['id']), {'status': 'expired', 'updatedAt': t})
    for s, r, ai_reason in picked:
        tags = [tg for tg in r.get('tags', []) if tg in weights]
        top = max(tags, key=lambda x: weights[x]) if tags else None
        reason = ai_reason or reasons.get(top, '') or 'Suggested for your current goals and wellbeing.'
        ref = db.collection('recommendations').document()
        wb.set(ref, {'studentId': uid, 'resourceId': r['id'],
                     'snapshot': {k: r.get(k) for k in ('title', 'type', 'url', 'durationMin')},
                     'ruleIds': ['ai_ranked'] if ai_reason else sorted(set(rule_ids.get(top, []))), 'reasonKey': 'ai' if ai_reason else top,
                     'reasonText': reason, 'score': s, 'status': 'new', 'batchId': batch_id, 'source': source,
                     'generatedAt': t, 'expiresAt': t + timedelta(days=90), 'updatedAt': t})
    await wb.commit()
    return {'batchId': batch_id, 'count': len(picked), 'source': source}
