import json
import logging
import time

import httpx

from .config import settings

log = logging.getLogger('rag.llm')
_c = None
_GEMINI_RETRY_DELAYS = (0.5, 1.0)
_GEMINI_RETRYABLE_STATUSES = {500, 502, 503, 504}


def client():
    global _c
    if _c is None:
        _c = httpx.Client(timeout=settings.llm_timeout)
    return _c


def enabled():
    p = settings.llm_provider
    if p == 'anthropic':
        return bool(settings.llm_api_key)
    if p == 'gemini':
        return bool(settings.llm_api_key)
    if p in ('openai', 'grok'):
        return bool(settings.llm_api_key or settings.llm_base_url)
    return False


def model(fast=False):
    m = (settings.llm_fast_model if fast else '') or settings.llm_model
    if m:
        return m
    if settings.llm_provider == 'anthropic':
        return 'claude-haiku-5-5' if fast else 'claude-sonnet-5-5'
    if settings.llm_provider == 'gemini':
        return 'gemini-3.6-flash'
    if settings.llm_provider == 'grok':
        return 'grok-3-mini' if fast else 'grok-3'
    return 'gpt-4o-mini'


def _gemini_contents(system, messages):
    parts = []
    if system:
        parts.append({'role': 'user', 'parts': [{'text': 'System instructions: ' + system}]})
    for m in messages:
        role = 'model' if m.get('role') == 'assistant' else 'user'
        parts.append({'role': role, 'parts': [{'text': str(m.get('content', ''))}]})
    if parts and parts[-1]['role'] == 'user':
        return parts
    parts.append({'role': 'user', 'parts': [{'text': 'Please respond.'}]})
    return parts


def _post_gemini(url, body):
    for attempt in range(len(_GEMINI_RETRY_DELAYS) + 1):
        response = client().post(
            url,
            headers={'x-goog-api-key': settings.llm_api_key},
            json=body,
        )
        try:
            response.raise_for_status()
            return response
        except httpx.HTTPStatusError as error:
            if (
                error.response.status_code not in _GEMINI_RETRYABLE_STATUSES
                or attempt == len(_GEMINI_RETRY_DELAYS)
            ):
                raise
            delay = _GEMINI_RETRY_DELAYS[attempt]
            log.warning(
                'Gemini returned HTTP %s; retrying in %.1f seconds (%s/%s)',
                error.response.status_code,
                delay,
                attempt + 1,
                len(_GEMINI_RETRY_DELAYS),
            )
            time.sleep(delay)


def _complete_gemini(system, messages, max_tokens, temperature):
    url = f'https://generativelanguage.googleapis.com/v1beta/models/{model()}:generateContent'
    body = {
        'contents': _gemini_contents(system, messages),
        'generationConfig': {'temperature': temperature, 'maxOutputTokens': max_tokens},
    }
    r = _post_gemini(url, body)
    data = r.json()
    cands = data.get('candidates') or []
    if not cands:
        return None
    parts = (((cands[0]).get('content') or {}).get('parts')) or []
    text = ''.join(p.get('text', '') for p in parts if isinstance(p, dict)).strip()
    return text or None


def _complete_openai_compatible(system, messages, max_tokens, temperature):
    if settings.llm_provider == 'grok':
        base = (settings.llm_base_url or 'https://api.x.ai/v1').rstrip('/')
    else:
        base = (settings.llm_base_url or 'https://api.openai.com/v1').rstrip('/')
    hdr = {'Authorization': f'Bearer {settings.llm_api_key}'} if settings.llm_api_key else {}
    r = client().post(base + '/chat/completions', headers=hdr, json={
        'model': model(), 'max_tokens': max_tokens, 'temperature': temperature,
        'messages': [{'role': 'system', 'content': system}] + messages})
    r.raise_for_status()
    return (r.json()['choices'][0]['message']['content'] or '').strip() or None


def complete(system, messages, max_tokens=None, temperature=0.3, fast=False):
    if not enabled():
        return None
    max_tokens = max_tokens or settings.llm_max_tokens
    try:
        if settings.llm_provider == 'anthropic':
            url = (settings.llm_base_url or 'https://api.anthropic.com').rstrip('/') + '/v1/messages'
            hdr = {'x-api-key': settings.llm_api_key, 'anthropic-version': '2023-06-01'}
            body = {'model': model(fast), 'max_tokens': max_tokens, 'system': system, 'messages': messages, 'temperature': temperature}
            r = client().post(url, headers=hdr, json=body)
            if r.status_code == 400:
                body.pop('temperature')
                r = client().post(url, headers=hdr, json=body)
            r.raise_for_status()
            return ''.join(b.get('text', '') for b in r.json()['content'] if b.get('type') == 'text').strip() or None
        if settings.llm_provider == 'gemini':
            return _complete_gemini(system, messages, max_tokens, temperature)
        return _complete_openai_compatible(system, messages, max_tokens, temperature)
    except Exception as e:
        log.warning('llm call failed: %s', type(e).__name__)
        return None


def parse_json(text):
    if not text:
        return None
    for o, c in (('{', '}'), ('[', ']')):
        a, b = text.find(o), text.rfind(c)
        if a != -1 and b > a:
            try:
                return json.loads(text[a:b + 1])
            except ValueError:
                continue
    return None


def complete_json(system, user, fast=True, max_tokens=500):
    return parse_json(complete(system, [{'role': 'user', 'content': user}], max_tokens=max_tokens, temperature=0.0, fast=fast))
