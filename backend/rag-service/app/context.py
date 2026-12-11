from .lang import PUNCT


def trim(text, n):
    if len(text) <= n:
        return text
    cut = text[:n]
    for sep in ('. ', '। ', '? ', '! '):
        i = cut.rfind(sep)
        if i > n * 0.5:
            return cut[:i + 1]
    return cut


def from_hits(ix, hits):
    out = []
    for n, (i, s) in enumerate(hits, 1):
        c = ix.chunks[i]
        out.append({'id': f'L{n}', 'title': c['docTitle'], 'text': c['text'], 'url': None, 'source': 'local', 'score': s, 'topic': c['topic'],
                    'language': c['language'], 'docId': c['docId'], 'chunkId': c['chunkId'], 'page': c['page']})
    return out


def merge(docs, max_docs=4, max_chars=2600):
    out, seen = [], []
    for d in docs:
        toks = {w.strip(PUNCT) for w in d['text'].lower().split()} - {''}
        if any(len(toks & s) / max(1, len(toks | s)) > 0.7 for s in seen):
            continue
        d = {**d, 'text': trim(d['text'], 700)}
        if out and sum(len(x['text']) for x in out) + len(d['text']) > max_chars:
            break
        seen.append(toks)
        out.append(d)
        if len(out) == max_docs:
            break
    return out
