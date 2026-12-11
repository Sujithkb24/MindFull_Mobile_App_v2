import numpy as np

from .lang import tokens


def search(ix, q, scope, alpha, k=10):
    n = len(ix.chunks)
    if not n:
        return []
    qv = ix.emb.enc([q], 'query')[0]
    dense = np.clip((ix.dense(qv) - ix.emb.floor) / ix.emb.span, 0, 1)
    bm = np.zeros(n)
    mask = np.zeros(n, dtype=bool)
    for lang in scope:
        if lang in ix.bm:
            m, idx = ix.bm[lang]
            bm[idx] = m.get_scores(tokens(q, lang) or ['_'])
            mask[idx] = True
    bm = np.maximum(bm, 0)
    bm = bm / (bm + 1.0)
    final = np.where(mask, alpha * dense + (1 - alpha) * bm, -1.0)
    order = np.argsort(-final)[:k]
    return [(int(i), float(final[i])) for i in order if final[i] >= 0]
