import json
import pickle
from pathlib import Path

import numpy as np
from rank_bm25 import BM25Plus as BM25Okapi

from .embed import get_embedder
from .lang import tokens


class Index:
    def __init__(self, chunks, vecs, meta, bm=None):
        self.chunks, self.vecs, self.meta = chunks, vecs, meta
        self.emb = get_embedder(meta['embeddingModel'])
        self.version = meta.get('version')
        self.langs = sorted({c['language'] for c in chunks})
        self.topics = sorted({c['topic'] for c in chunks})
        self.bm = bm or self._bm()
        self.faiss = None
        try:
            import faiss
            ix = faiss.IndexFlatIP(vecs.shape[1])
            ix.add(vecs)
            self.faiss = ix
        except Exception:
            pass

    def _bm(self):
        out = {}
        for lang in self.langs:
            idx = [i for i, c in enumerate(self.chunks) if c['language'] == lang]
            out[lang] = (BM25Okapi([tokens(self.chunks[i]['text'], lang) or ['_'] for i in idx]), idx)
        return out

    def dense(self, qv):
        if self.faiss is not None:
            s, i = self.faiss.search(qv[None, :], len(self.chunks))
            out = np.zeros(len(self.chunks), dtype='float32')
            out[i[0]] = s[0]
            return out
        return self.vecs @ qv

    def save(self, d):
        d = Path(d)
        d.mkdir(parents=True, exist_ok=True)
        (d / 'chunks.jsonl').write_text('\n'.join(json.dumps(c, ensure_ascii=False, default=str) for c in self.chunks), encoding='utf-8')
        (d / 'meta.json').write_text(json.dumps(self.meta, ensure_ascii=False, indent=1), encoding='utf-8')
        np.save(d / 'vectors.npy', self.vecs)
        with open(d / 'bm25.pkl', 'wb') as f:
            pickle.dump(self.bm, f)

    @classmethod
    def load(cls, d):
        d = Path(d)
        chunks = [json.loads(l) for l in (d / 'chunks.jsonl').read_text(encoding='utf-8').splitlines() if l.strip()]
        meta = json.loads((d / 'meta.json').read_text(encoding='utf-8'))
        with open(d / 'bm25.pkl', 'rb') as f:
            bm = pickle.load(f)
        return cls(chunks, np.load(d / 'vectors.npy'), meta, bm)


def build(chunks, embedder, version):
    vecs = embedder.enc([c['text'] for c in chunks], 'passage')
    keep = []
    for lang in sorted({c['language'] for c in chunks}):
        idx = [i for i, c in enumerate(chunks) if c['language'] == lang]
        done = []
        for i in idx:
            if done and float(np.max(vecs[done] @ vecs[i])) > 0.95:
                continue
            done.append(i)
        keep += done
    keep.sort()
    chunks = [{**chunks[i], 'indexVersion': version} for i in keep]
    meta = {'version': version, 'embeddingModel': embedder.name, 'embeddingDim': int(vecs.shape[1]), 'chunkCount': len(chunks),
            'docCount': len({c['docId'] for c in chunks})}
    return Index(chunks, vecs[keep], meta)
