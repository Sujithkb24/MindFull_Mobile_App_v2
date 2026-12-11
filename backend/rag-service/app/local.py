from .lang import tokens
from .retrieval import search

PRON = ('it', 'that', 'this', 'they', 'those', 'what about', 'and ', 'how about')


def rewrite(q, history, lang):
    prev = next((h['text'] for h in reversed(history or []) if h['role'] == 'user'), None)
    if prev and (len(q.split()) < 5 or q.lower().startswith(PRON)):
        kw = tokens(prev, lang)[:6]
        return ' '.join(kw) + ' ' + q if lang != 'kn' else prev + ' ' + q
    return q


def retrieve(ix, q, lang, cfg):
    enabled = cfg.get('enabledLanguages', ['en', 'hi', 'kn'])
    alpha = cfg.get('hybridAlphaByLang', {}).get(lang, cfg.get('hybridAlpha', 0.6))
    hits = search(ix, q, [lang], alpha, 10) if lang in enabled and lang in ix.langs else []
    if not hits or hits[0][1] < cfg.get('minScore', 0.35):
        allh = search(ix, q, ix.langs, alpha, 10)
        if allh and (not hits or allh[0][1] > hits[0][1]):
            hits = allh
    return hits[:cfg.get('topK', 5)]
