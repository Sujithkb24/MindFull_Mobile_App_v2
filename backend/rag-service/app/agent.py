import logging

from . import context, decision, evaluator, guard, llm, prompt, websearch
from .answering import CONTENT
from .local import retrieve, rewrite

log = logging.getLogger('rag.agent')


def run(ix, req, lang, text, cfg):
    history, personal = req.get('history') or [], req.get('personal')
    need = decision.needs_knowledge(text, history, lang)
    trace = {'retrievalDecision': need, 'localHits': 0, 'webUsed': False, 'evaluation': None}
    sel, kb_topics = [], websearch.kb_topics(text)
    if need:
        q = rewrite(text, history, lang)
        hits = retrieve(ix, q, lang, cfg) if ix is not None and ix.chunks else []
        docs = context.from_hits(ix, hits) if hits else []
        trace['localHits'] = len(docs)
        best = hits[0][1] if hits else 0.0
        if cfg.get('webSearch') and websearch.enabled() and best < cfg.get('webThreshold', 0.5):
            wq = websearch.safe_query(text)
            if wq:
                docs += websearch.search(wq)
        grades = evaluator.evaluate(text, docs)
        kept, mode = evaluator.rank(docs, grades, cfg.get('minScore', 0.35))
        trace['evaluation'] = mode
        sel = context.merge(kept)
        trace['webUsed'] = any(d['source'] == 'web' for d in sel)
    system, messages = prompt.build(lang, personal, history, sel, text)
    out = llm.complete(system, messages)
    if not out or not guard.ok(out):
        log.info('generation rejected or unavailable')
        return None
    clean, used = guard.finalize(out, sel)
    if not clean:
        return None
    sources = [{'docId': d['docId'], 'chunkId': d['chunkId'], 'title': d['title'], 'topic': d['topic'], 'page': d['page'], 'url': d['url'],
                'reviewed': d['source'] == 'local'} for d in used]
    topics = list(dict.fromkeys([d['topic'] for d in used if d['source'] == 'local'] + kb_topics))
    fups = []
    for t in topics:
        fups += CONTENT.get(t, {}).get('questions', {}).get(lang) or []
    conf = round(max((d['score'] for d in sel), default=0.0), 2)
    return {'answerType': 'generated', 'text': clean, 'sources': sources, 'confidence': conf,
            'intent': 'wellness_question' if sel else 'support_conversation', 'language': lang, 'flags': [],
            'suggestedFollowUps': list(dict.fromkeys(fups))[:3], 'topics': topics, 'trace': trace}
