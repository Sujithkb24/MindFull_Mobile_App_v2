import time

from . import agent, answering, decision, llm, safety, templates
from .lang import detect, normalise
from .local import PRON, retrieve, rewrite  # noqa: F401


def answer(ix, req):
    t0 = time.perf_counter()
    cfg = req.get('config') or {}
    text = normalise(req['text'])
    lang = detect(text, req.get('language', 'auto'))
    emb = ix.emb if ix is not None else None
    v = safety.check(text, emb)
    r = None
    if v == 'crisis':
        r = templates.crisis(lang, req.get('helplines', []))
    elif v == 'out_of_scope':
        r = templates.out_of_scope(lang)
    elif v in ('greeting', 'thanks'):
        r = templates.smalltalk(v, lang)
    else:
        if cfg.get('generation', True) and llm.enabled():
            r = agent.run(ix, req, lang, text, cfg)
        if r is None:
            r = extractive(ix, req, lang, text, cfg)
    r['indexVersion'] = ix.version if ix is not None else None
    r['latencyMs'] = int((time.perf_counter() - t0) * 1000)
    return r


def extractive(ix, req, lang, text, cfg):
    need = decision.needs_knowledge(text, req.get('history') or [], lang)
    if ix is None or not ix.chunks:
        return templates.fallback(lang, []) if need else templates.empathy(lang, [])
    q = rewrite(text, req.get('history'), lang)
    hits = retrieve(ix, q, lang, cfg)
    if not hits or hits[0][1] < cfg.get('minScore', 0.35):
        return templates.fallback(lang, ix.topics) if need else templates.empathy(lang, ix.topics)
    return answering.build(ix, q, hits, lang)
