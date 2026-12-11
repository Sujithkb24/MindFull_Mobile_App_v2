import hashlib
import re
from collections import Counter
from pathlib import Path

from .lang import normalise

SPLIT = {'hi': re.compile(r'(?<=[।?!.])\s+'), 'default': re.compile(r'(?<=[.?!])\s+')}
NUM = re.compile(r'^\s*(\d+[.)]|[-*•])\s+')


def parse_md(txt):
    meta, body = {}, txt
    if txt.startswith('---'):
        _, fm, body = txt.split('---', 2)
        for line in fm.strip().splitlines():
            k, _, v = line.partition(':')
            meta[k.strip()] = v.strip()
    return meta, body.strip()


def sentences(text, lang):
    out = []
    for line in text.splitlines():
        line = NUM.sub('', line.strip())
        if line:
            out += [s.strip() for s in SPLIT.get(lang, SPLIT['default']).split(line) if s.strip()]
    return out


def chunk_text(text, lang, target=250, overlap=0.15):
    sents, chunks, cur, words = sentences(text, lang), [], [], 0
    for s in sents:
        w = len(s.split())
        if cur and words + w > target:
            chunks.append(' '.join(cur))
            keep = cur[-max(1, int(len(cur) * overlap)):] if overlap else []
            cur, words = list(keep), sum(len(x.split()) for x in keep)
        cur.append(s)
        words += w
    if cur and (not chunks or ' '.join(cur) != chunks[-1]):
        chunks.append(' '.join(cur))
    return chunks


def sections(body):
    out, sec, buf = [], None, []
    for line in body.splitlines():
        if line.startswith('#'):
            if buf:
                out.append((sec, '\n'.join(buf)))
            sec, buf = line.lstrip('# ').strip(), []
        else:
            buf.append(line)
    if buf:
        out.append((sec, '\n'.join(buf)))
    return out


def extract_pdf(path):
    import fitz
    pages = [p.get_text() for p in fitz.open(path)]
    lines = Counter(l.strip() for p in pages for l in set(p.splitlines()) if l.strip())
    rep = {l for l, c in lines.items() if len(pages) > 2 and c > 0.4 * len(pages)}
    out = []
    for p in pages:
        t = '\n'.join(l for l in p.splitlines() if l.strip() not in rep and not l.strip().isdigit())
        out.append(re.sub(r'-\n(\w)', r'\1', t))
    full = ''.join(out)
    if full and (full.count('\ufffd') / len(full) > 0.05):
        raise ValueError('needs_ocr_or_retyping')
    return out


def ingest_file(path, meta):
    if not meta.get('reviewedBy'):
        raise ValueError('source_not_reviewed')
    path = Path(path)
    doc_id, lang = meta['docId'], meta.get('language', 'en')
    parts = []
    if path.suffix == '.md':
        m, body = parse_md(path.read_text(encoding='utf-8'))
        meta = {**m, **{k: v for k, v in meta.items() if v}}
        lang = meta.get('language', lang)
        parts = [(s, 1, t) for s, t in sections(normalise_keep(body))]
    elif path.suffix == '.pdf':
        parts = [(None, i + 1, normalise_keep(t)) for i, t in enumerate(extract_pdf(path))]
    else:
        raise ValueError('unsupported_file_type')
    out, seen, pos = [], set(), 0
    for sec, page, text in parts:
        for c in chunk_text(text, lang):
            h = hashlib.sha256(c.encode()).hexdigest()
            if h in seen:
                continue
            seen.add(h)
            out.append({'chunkId': f'{doc_id}-{pos:03d}', 'docId': doc_id, 'docTitle': meta.get('title', doc_id), 'topic': meta.get('topic', 'general'), 'language': lang,
                        'section': sec, 'page': page, 'position': pos, 'text': c, 'tokenCount': len(c.split()), 'contentHash': h})
            pos += 1
    return out


def normalise_keep(t):
    return '\n'.join(normalise(l) for l in t.splitlines())
