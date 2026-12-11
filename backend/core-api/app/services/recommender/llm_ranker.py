import json
import logging

import httpx

from ...core.config import settings

log = logging.getLogger('recommender.llm')

SYSTEM = """You are a wellbeing recommendation assistant for a student app.
Choose recommendations only from the provided resource catalog. Output JSON only.
Rules:
- Do not diagnose, prescribe, or mention medication/dosages.
- Do not give crisis or self-harm instructions.
- Be supportive, brief, and specific to the student's goals and recent mood/activity signals.
- Reasons must be one short sentence, user-facing, and non-clinical."""


def enabled():
    return settings.llm_provider == 'gemini' and bool(settings.llm_api_key)


def _safe_float(v, default=0.0):
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def _summary(feats, prof):
    return {
        'goals': prof.get('goals', []),
        'contentPreferences': (prof.get('preferences') or {}).get('contentTypes', []),
        'languagePreferences': (prof.get('preferences') or {}).get('languages', ['en']),
        'activityGoals': prof.get('activityGoals', {}),
        'moodAvg7d': feats.get('mood.avg7d'),
        'moodStress7d': feats.get('mood.stress7d'),
        'moodTrend': feats.get('mood.trend'),
        'sleepAvgHours7d': feats.get('sleep.avgHours7d'),
        'stepsAvg7d': feats.get('steps.avg7d'),
        'screeningBands': {
            k.replace('.band', ''): v for k, v in feats.items() if k.endswith('.band')
        },
    }


def _candidates(resources):
    out = []
    for r in resources:
        out.append({
            'id': r.get('id'),
            'title': r.get('title'),
            'type': r.get('type'),
            'durationMin': r.get('durationMin'),
            'tags': r.get('tags', []),
            'language': r.get('language'),
            'description': (r.get('description') or '')[:180],
        })
    return out


def _parse(text):
    if not text:
        return None
    a, b = text.find('{'), text.rfind('}')
    if a == -1 or b <= a:
        return None
    try:
        return json.loads(text[a:b + 1])
    except ValueError:
        return None


def _validate(payload, resources, limit):
    if not isinstance(payload, dict):
        return None
    picks = payload.get('picks')
    if not isinstance(picks, list):
        return None
    by_id = {r['id']: r for r in resources if r.get('id')}
    out, seen = [], set()
    for p in picks:
        if not isinstance(p, dict):
            continue
        rid = p.get('resourceId')
        if rid not in by_id or rid in seen:
            continue
        reason = str(p.get('reason') or '').strip()
        if len(reason) > 180:
            reason = reason[:177].rstrip() + '...'
        score = max(0.0, min(100.0, _safe_float(p.get('score'), 0.0)))
        out.append((score, by_id[rid], reason))
        seen.add(rid)
        if len(out) == limit:
            break
    return out or None


async def rank_with_gemini(resources, feats, prof, lang, limit=6):
    if not enabled() or not resources:
        return None
    prompt = {
        'language': lang,
        'student': _summary(feats, prof),
        'resources': _candidates(resources),
        'task': f'Pick up to {limit} resources. Prefer variety and relevance to goals and recent mood/activity. Return JSON: {{"picks":[{{"resourceId":"id","score":0-100,"reason":"one short sentence"}}]}}',
    }
    url = f'https://generativelanguage.googleapis.com/v1beta/models/{settings.llm_model}:generateContent'
    body = {
        'systemInstruction': {'parts': [{'text': SYSTEM}]},
        'contents': [{'role': 'user', 'parts': [{'text': json.dumps(prompt, ensure_ascii=False)}]}],
        'generationConfig': {
            'temperature': 0.2,
            'maxOutputTokens': settings.llm_max_output_tokens,
            'responseMimeType': 'application/json',
        },
    }
    try:
        async with httpx.AsyncClient(timeout=settings.llm_timeout) as client:
            r = await client.post(url, params={'key': settings.llm_api_key}, json=body)
        r.raise_for_status()
        data = r.json()
        parts = (((data.get('candidates') or [{}])[0]).get('content') or {}).get('parts') or []
        text = ''.join(p.get('text', '') for p in parts if isinstance(p, dict))
        return _validate(_parse(text), resources, limit)
    except Exception as e:
        log.warning('gemini recommendation failed: %s', type(e).__name__)
        return None
