import json
from pathlib import Path

from .pipeline import retrieve


def evaluate(ix, path, cfg=None):
    p = Path(path)
    if not p.exists() or ix is None:
        return {}
    cfg = cfg or {}
    per = {}
    for g in json.loads(p.read_text(encoding='utf-8')):
        lang = g.get('lang', 'en')
        hits = retrieve(ix, g['q'], lang, cfg)
        docs = [ix.chunks[i]['docId'] for i, _ in hits]
        m = per.setdefault(lang, {'n': 0, 'ans': 0, 'rec': 0, 'rr': 0.0, 'noans': 0, 'noans_ok': 0})
        m['n'] += 1
        if g.get('answerable', True):
            m['ans'] += 1
            ranks = [docs.index(d) + 1 for d in g['expectDocs'] if d in docs]
            if ranks:
                m['rec'] += 1
                m['rr'] += 1 / min(ranks)
        else:
            m['noans'] += 1
            if not hits or hits[0][1] < cfg.get('minScore', 0.35):
                m['noans_ok'] += 1
    out = {}
    for lang, m in per.items():
        out[lang] = {'questions': m['n'], 'recallAt5': round(m['rec'] / m['ans'], 3) if m['ans'] else None, 'mrr': round(m['rr'] / m['ans'], 3) if m['ans'] else None,
                     'noAnswerAccuracy': round(m['noans_ok'] / m['noans'], 3) if m['noans'] else None}
    tot = {k: [v[k] for v in out.values() if v[k] is not None] for k in ('recallAt5', 'mrr', 'noAnswerAccuracy')}
    out['overall'] = {k: round(sum(v) / len(v), 3) if v else None for k, v in tot.items()}
    return out
