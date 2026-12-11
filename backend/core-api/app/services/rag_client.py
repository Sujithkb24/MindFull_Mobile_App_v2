import logging

import httpx

from ..core.config import settings
from .i18n import tr

log = logging.getLogger('mindfull.rag')
_c = None


def client():
    global _c
    if _c is None:
        _c = httpx.AsyncClient(timeout=60)
    return _c


async def post(path, payload, timeout=60):
    r = await client().post(f'{settings.rag_service_url}/internal/rag/{path}', headers={'X-Internal-Token': settings.rag_token}, json=payload, timeout=timeout)
    r.raise_for_status()
    return r.json()


async def query(text, history, language, config, helplines, personal=None):
    try:
        return await post('query', {'text': text, 'history': history, 'language': language, 'config': config, 'helplines': helplines, 'personal': personal})
    except Exception as e:
        log.warning('rag unavailable: %s', e)
        lang = language if language in ('en', 'hi', 'kn') else 'en'
        return {'answerType': 'fallback', 'text': tr('rag_unavailable', lang), 'sources': [], 'confidence': 0.0,
                'intent': 'unknown', 'language': lang, 'flags': [], 'suggestedFollowUps': [], 'topics': []}


async def reflect_turn(history, language):
    try:
        return await post('reflect/turn', {'history': history, 'language': language})
    except Exception as e:
        log.warning('reflect turn failed: %s', e)
        return None


async def reflect_episode(turns, mood_samples, reflections, memory, recent, language):
    try:
        return await post('reflect/episode', {'turns': turns, 'moodSamples': mood_samples, 'reflections': reflections, 'memory': memory,
                                              'recentEpisodes': recent, 'language': language}, timeout=120)
    except Exception as e:
        log.warning('reflect episode failed: %s', e)
        return None
