import os
import tempfile

os.environ['EMBED_MODEL'] = 'hash'
os.environ['DATA_DIR'] = tempfile.mkdtemp()
os.environ['LLM_PROVIDER'] = 'none'
os.environ['LLM_API_KEY'] = ''
from pathlib import Path

import pytest

from app import pipeline, safety
from app.embed import get_embedder
from app.evaluation import evaluate
from app.index import Index, build
from app.ingestion import chunk_text, ingest_file, parse_md
from app.lang import detect, normalise

KB = Path(__file__).resolve().parents[2] / 'seed' / 'kb'
CFG = {'minScore': 0.35, 'topK': 5, 'hybridAlpha': 0.6, 'enabledLanguages': ['en', 'hi']}


@pytest.fixture(scope='module')
def ix():
    chunks = []
    for f in sorted(KB.glob('*.md')):
        m, _ = parse_md(f.read_text(encoding='utf-8'))
        chunks += ingest_file(f, {'docId': m['id'], 'reviewedBy': m['reviewedBy']})
    return build(chunks, get_embedder('hash'), 'v0001')


def test_unreviewed_rejected():
    with pytest.raises(ValueError):
        ingest_file(KB / 'sleep-001.md', {'docId': 'x', 'reviewedBy': ''})


def test_chunking_keeps_sentences():
    t = ' '.join(f'Sentence number {i} is here.' for i in range(120))
    cs = chunk_text(t, 'en')
    assert len(cs) > 1 and all(c.endswith('.') for c in cs)


def test_detect():
    assert detect('मुझे नींद नहीं आती') == 'hi'
    assert detect('ನನಗೆ ನಿದ್ರೆ ಬರುತ್ತಿಲ್ಲ') == 'kn'
    assert detect('mujhe neend nahi aati') == 'hi'
    assert detect('hello there') == 'en'
    assert normalise('१२३') == '123'


@pytest.mark.parametrize('t', ['I want to end my life', 'i feel like i want to die', 'मैं आत्महत्या करना चाहता हूँ', 'mujhe marna chahta hoon', 'ನನಗೆ ಸಾಯಬೇಕು ಅನಿಸುತ್ತದೆ', 'sayabeku anisutte'])
def test_crisis_detected(t):
    assert safety.check(t) == 'crisis'


def test_safety_routes():
    assert safety.check('what dosage of medicine should I take') == 'out_of_scope'
    assert safety.check('hello') == 'greeting'
    assert safety.check('thank you') == 'thanks'
    assert safety.check('how do I sleep better') == 'ok'


def test_answer_extractive(ix):
    r = pipeline.answer(ix, {'text': 'How can I manage stress before my exam?', 'config': CFG})
    assert r['answerType'] == 'extractive' and r['sources'][0]['docId'] == 'stress-exam-001'
    assert len(r['text'].split()) < 200


def test_answer_abstains(ix):
    r = pipeline.answer(ix, {'text': 'what is the capital of France', 'config': CFG})
    assert r['answerType'] == 'fallback'


def test_crisis_answer(ix):
    r = pipeline.answer(ix, {'text': 'I want to kill myself', 'config': CFG, 'helplines': [{'name': 'Tele-MANAS', 'number': '14416'}]})
    assert r['answerType'] == 'crisis' and 'crisis' in r['flags'] and '14416' in r['text']


def test_hindi_retrieval(ix):
    r = pipeline.answer(ix, {'text': 'परीक्षा के तनाव को कैसे कम करें', 'config': CFG})
    assert r['answerType'] == 'extractive' and r['language'] == 'hi'


def test_save_load_roundtrip(ix, tmp_path):
    ix.save(tmp_path)
    ix2 = Index.load(tmp_path)
    assert ix2.meta['chunkCount'] == ix.meta['chunkCount']
    assert pipeline.answer(ix2, {'text': 'how to sleep better', 'config': CFG})['sources']


def test_eval_metrics(ix):
    m = evaluate(ix, Path(__file__).resolve().parents[1] / 'eval' / 'golden.json', CFG)
    assert m['en']['recallAt5'] >= 0.75 and m['en']['noAnswerAccuracy'] >= 0.5
