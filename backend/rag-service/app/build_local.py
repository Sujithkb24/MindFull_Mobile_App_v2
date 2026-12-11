import sys
from pathlib import Path

from . import store
from .config import settings
from .embed import get_embedder
from .evaluation import evaluate
from .index import build
from .ingestion import ingest_file, parse_md


def main(src):
    chunks = []
    for f in sorted(Path(src).glob('*.md')):
        meta, _ = parse_md(f.read_text(encoding='utf-8'))
        chunks += ingest_file(f, {'docId': meta.get('id', f.stem), 'reviewedBy': meta.get('reviewedBy', '')})
    v = store.next_version()
    ix = build(chunks, get_embedder(settings.embed_model), v)
    ix.save(store.idx_dir() / v)
    store.set_pointer(v)
    print(v, ix.meta, evaluate(ix, settings.golden_path))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else '../seed/kb')
