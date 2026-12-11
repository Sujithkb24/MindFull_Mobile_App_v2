import logging
import zlib

import numpy as np

log = logging.getLogger('rag.embed')
_cache = {}


class Embedder:
    def __init__(self, name):
        self.name, self.m, self.dim = name, None, 384
        if name != 'hash':
            try:
                from sentence_transformers import SentenceTransformer
                self.m = SentenceTransformer(name)
                self.dim = self.m.get_sentence_embedding_dimension()
            except Exception as e:
                log.warning('embedding model %s unavailable (%s); using hash fallback', name, e)
                self.name = 'hash'
        self.floor, self.span = (0.7, 0.3) if 'e5' in self.name else (0.0, 0.5)

    def enc(self, texts, kind='passage'):
        if self.m is not None:
            pre = ('query: ' if kind == 'query' else 'passage: ') if 'e5' in self.name else ''
            return np.asarray(self.m.encode([pre + t for t in texts], batch_size=64, normalize_embeddings=True), dtype='float32')
        out = np.zeros((len(texts), self.dim), dtype='float32')
        for i, t in enumerate(texts):
            w = f' {t.lower()} '
            for n in (3, 4):
                for j in range(len(w) - n + 1):
                    h = zlib.crc32(w[j:j + n].encode())
                    out[i, h % self.dim] += 1.0 if (h >> 16) & 1 else -1.0
            nrm = np.linalg.norm(out[i])
            if nrm:
                out[i] /= nrm
        return out


def get_embedder(name):
    if name not in _cache:
        _cache[name] = Embedder(name)
    return _cache[name]
