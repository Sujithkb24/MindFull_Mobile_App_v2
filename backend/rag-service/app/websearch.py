import logging

import httpx

from .config import settings

log = logging.getLogger('rag.web')
TERMS = {
    'exam stress': ['exam', 'test anxiety', 'परीक्षा', 'pariksha', 'ಪರೀಕ್ಷೆ', 'pareekshe'],
    'stress': ['stress', 'pressure', 'तनाव', 'दबाव', 'tanav', 'ಒತ್ತಡ', 'ottada'],
    'sleep': ['sleep', 'insomnia', 'नींद', 'neend', 'ನಿದ್ರೆ', 'nidre'],
    'anxiety': ['anxi', 'worry', 'worried', 'overthink', 'चिंता', 'घबराहट', 'chinta', 'ghabrahat', 'ಚಿಂತೆ', 'ಆತಂಕ', 'chinte'],
    'focus': ['focus', 'concentrat', 'distract', 'procrastinat', 'ध्यान', 'एकाग्र', 'ಗಮನ', 'ಏಕಾಗ್ರತೆ'],
    'low mood': ['sad', 'low mood', 'depress', 'उदास', 'udaas', 'ದುಃಖ', 'ಬೇಸರ'],
    'loneliness': ['lonely', 'loneliness', 'homesick', 'अकेल', 'akela', 'ಒಂಟಿ'],
    'breathing': ['breath', 'साँस', 'सांस', 'saans', 'ಉಸಿರ'],
    'relationships': ['friend', 'relationship', 'breakup', 'roommate', 'दोस्त', 'dost', 'ಸ್ನೇಹಿತ'],
    'motivation': ['motivat', 'burnout', 'प्रेरणा', 'ಪ್ರೇರಣೆ'],
}
KB_TOPIC = {'exam stress': 'stress', 'stress': 'stress', 'sleep': 'sleep', 'anxiety': 'anxiety', 'focus': 'focus', 'breathing': 'breathing'}


def topics_in(text):
    t = text.lower()
    return [k for k, v in TERMS.items() if any(w in t for w in v)]


def kb_topics(text):
    return list(dict.fromkeys(KB_TOPIC[k] for k in topics_in(text) if k in KB_TOPIC))


def safe_query(text):
    terms = topics_in(text)[:2]
    return f"evidence-based coping tips for students: {', '.join(terms)}" if terms else None


def enabled():
    return bool(settings.tavily_api_key)


def search(query):
    if not enabled() or not query:
        return []
    try:
        r = httpx.post('https://api.tavily.com/search', headers={'Authorization': f'Bearer {settings.tavily_api_key}'}, timeout=10, json={
            'query': query, 'search_depth': 'basic', 'max_results': settings.web_max_results, 'include_answer': False,
            'include_raw_content': False, 'include_domains': [d.strip() for d in settings.web_domains.split(',') if d.strip()]})
        r.raise_for_status()
        out = []
        for i, x in enumerate(r.json().get('results', []), 1):
            out.append({'id': f'W{i}', 'title': x.get('title', ''), 'text': x.get('content', ''), 'url': x.get('url'), 'source': 'web',
                        'score': float(x.get('score') or 0), 'topic': 'web', 'language': 'en', 'docId': None, 'chunkId': None, 'page': None})
        return out
    except Exception as e:
        log.warning('web search failed: %s', type(e).__name__)
        return []
