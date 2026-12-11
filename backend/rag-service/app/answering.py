import json
from pathlib import Path


from . import templates
from .ingestion import sentences

CONTENT = json.loads((Path(__file__).parent / 'content.json').read_text(encoding='utf-8'))
MAX_WORDS, MAX_SENTS = 120, 6


def build(ix, q, hits, lang, started=None):
    top = [(ix.chunks[i], s) for i, s in hits[:3]]
    sents = []
    for r, (c, _) in enumerate(top):
        for j, t in enumerate(sentences(c['text'], c['language'])):
            sents.append((t, r, j))
    vecs = ix.emb.enc([s[0] for s in sents], 'passage')
    rel = vecs @ ix.emb.enc([q], 'query')[0]
    chosen, words = [], 0
    while len(chosen) < min(MAX_SENTS, len(sents)) and words < MAX_WORDS:
        best, bs = None, -9
        for i in range(len(sents)):
            if i in chosen:
                continue
            red = max((float(vecs[i] @ vecs[j]) for j in chosen), default=0.0)
            sc = 0.7 * float(rel[i]) - 0.3 * red
            if sc > bs:
                best, bs = i, sc
        if words + len(sents[best][0].split()) > MAX_WORDS and chosen:
            break
        chosen.append(best)
        words += len(sents[best][0].split())
    chosen.sort(key=lambda i: (sents[i][1], sents[i][2]))
    used = sorted({sents[i][1] for i in chosen})
    top_chunk = top[0][0]
    clang = top_chunk['language']
    topic = top_chunk['topic']
    parts = [templates.get('opening', clang), ' '.join(sents[i][0] for i in chosen)]
    close = CONTENT.get(topic, {}).get('closing', {}).get(clang)
    if close:
        parts.append(close)
    if clang != lang:
        parts.append(templates.get('cross_note', lang))
    seen, sources = set(), []
    for r in used:
        c = top[r][0]
        if c['chunkId'] not in seen:
            seen.add(c['chunkId'])
            sources.append({'docId': c['docId'], 'chunkId': c['chunkId'], 'title': c['docTitle'], 'topic': c['topic'], 'page': c['page']})
    topics = list(dict.fromkeys(top[r][0]['topic'] for r in used))
    fups = []
    for t in topics:
        qs = CONTENT.get(t, {}).get('questions', {})
        fups += qs.get(lang) or []
    return {'answerType': 'extractive', 'text': ' '.join(parts), 'sources': sources, 'confidence': round(top[0][1], 2), 'intent': 'wellness_question',
            'language': lang, 'flags': [], 'suggestedFollowUps': list(dict.fromkeys(fups))[:3], 'topics': topics}
