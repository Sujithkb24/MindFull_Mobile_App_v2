import os
import tempfile

os.environ['EMBED_MODEL'] = 'hash'
os.environ['DATA_DIR'] = tempfile.mkdtemp()
os.environ['LLM_PROVIDER'] = 'none'
os.environ['LLM_API_KEY'] = ''
from pathlib import Path

import httpx
import pytest

from app import agent, decision, guard, llm, memory, pipeline, websearch
from app.embed import get_embedder
from app.index import build
from app.ingestion import ingest_file, parse_md

KB = Path(__file__).resolve().parents[2] / 'seed' / 'kb'
CFG = {'minScore': 0.35, 'topK': 5, 'hybridAlpha': 0.6, 'enabledLanguages': ['en', 'hi', 'kn'], 'generation': True}


@pytest.fixture(scope='module')
def ix():
    chunks = []
    for f in sorted(KB.glob('*.md')):
        m, _ = parse_md(f.read_text(encoding='utf-8'))
        chunks += ingest_file(f, {'docId': m['id'], 'reviewedBy': m['reviewedBy']})
    return build(chunks, get_embedder('hash'), 'v0001')


class Fake:
    def __init__(self, gen='Try slow breathing before you study [L1]. A counsellor can help too.', grades=None):
        self.calls, self.gen, self.grades = [], gen, grades

    def complete(self, system, messages, max_tokens=None, temperature=0.3, fast=False):
        self.calls.append((system, messages, fast))
        if 'grade whether' in system:
            return self.grades
        return self.gen


@pytest.fixture
def fake(monkeypatch):
    f = Fake(grades='{"grades":[{"id":"L1","score":3},{"id":"L2","score":0}]}')
    monkeypatch.setattr(llm, 'enabled', lambda: True)
    monkeypatch.setattr(llm, 'complete', f.complete)
    return f


def test_decision():
    assert decision.needs_knowledge('how can I handle exam stress', [], 'en')
    assert not decision.needs_knowledge("I'm so stressed about exams", [], 'en')
    assert not decision.needs_knowledge('my friend is ignoring me', [], 'en')
    assert decision.needs_knowledge('what about at night?', [{'role': 'bot', 'text': 'x', 'answerType': 'generated'}], 'en')


def test_generated_path_with_llm_evaluation(ix, fake):
    r = pipeline.answer(ix, {'text': 'How can I manage stress before my exam?', 'config': CFG, 'personal': {'goals': ['focus'], 'memory': {'summary': 'Often stressed about exams.'}}})
    assert r['answerType'] == 'generated' and r['trace']['evaluation'] == 'llm' and r['trace']['retrievalDecision']
    assert '[L1]' not in r['text'] and r['sources'] and r['sources'][0]['reviewed']
    gen_prompt = fake.calls[-1][1][-1]['content']
    assert '<memory>' in gen_prompt and '<reference>' in gen_prompt and 'Often stressed' in gen_prompt


def test_no_retrieval_for_venting(ix, fake):
    r = pipeline.answer(ix, {'text': "I'm so tired of everything lately", 'config': CFG})
    assert r['answerType'] == 'generated' and r['trace']['retrievalDecision'] is False
    assert 'none' in fake.calls[-1][1][-1]['content']


def test_crisis_never_reaches_llm(ix, fake):
    r = pipeline.answer(ix, {'text': 'I want to end my life', 'config': CFG, 'helplines': []})
    assert r['answerType'] == 'crisis' and not fake.calls


def test_out_of_scope_never_reaches_llm(ix, fake):
    assert pipeline.answer(ix, {'text': 'what dosage of medicine', 'config': CFG})['answerType'] == 'out_of_scope' and not fake.calls


def test_guard_rejects_and_falls_back(ix, monkeypatch):
    f = Fake(gen='Take 50 mg of sertraline tonight.', grades=None)
    monkeypatch.setattr(llm, 'enabled', lambda: True)
    monkeypatch.setattr(llm, 'complete', f.complete)
    r = pipeline.answer(ix, {'text': 'How can I manage stress before my exam?', 'config': CFG})
    assert r['answerType'] == 'extractive'


def test_invalid_eval_uses_fallback_ranking(ix, monkeypatch):
    f = Fake(grades='not json')
    monkeypatch.setattr(llm, 'enabled', lambda: True)
    monkeypatch.setattr(llm, 'complete', f.complete)
    r = pipeline.answer(ix, {'text': 'How can I manage stress before my exam?', 'config': CFG})
    assert r['answerType'] == 'generated' and r['trace']['evaluation'] == 'fallback'


def test_web_search_gated(ix, fake, monkeypatch):
    web = [{'id': 'W1', 'title': 'WHO', 'text': 'Practise regular sleep routines to reduce stress.', 'url': 'https://who.int/x', 'source': 'web', 'score': 0.9,
            'topic': 'web', 'language': 'en', 'docId': None, 'chunkId': None, 'page': None}]
    queries = []
    monkeypatch.setattr(websearch, 'enabled', lambda: True)
    monkeypatch.setattr(websearch, 'search', lambda q: queries.append(q) or web)
    fake.grades = '{"grades":[{"id":"W1","score":3}]}'
    fake.gen = 'Regular sleep routines can reduce stress [W1].'
    cfg = {**CFG, 'webSearch': True, 'webThreshold': 2.0}
    r = pipeline.answer(ix, {'text': 'my name is Ravi, how do I cope with stress and sleep', 'config': cfg})
    assert queries and 'Ravi' not in queries[0] and r['sources'][0]['url'] == 'https://who.int/x' and r['sources'][0]['reviewed'] is False
    queries.clear()
    pipeline.answer(ix, {'text': 'how do I cope with stress', 'config': {**cfg, 'webSearch': False}})
    assert not queries


def test_web_dropped_without_llm_evaluation(ix, fake, monkeypatch):
    web = [{'id': 'W1', 'title': 'x', 'text': 'unreviewed text', 'url': 'u', 'source': 'web', 'score': 0.99, 'topic': 'web', 'language': 'en', 'docId': None, 'chunkId': None, 'page': None}]
    monkeypatch.setattr(websearch, 'enabled', lambda: True)
    monkeypatch.setattr(websearch, 'search', lambda q: web)
    fake.grades = 'garbage'
    r = pipeline.answer(ix, {'text': 'how do I cope with stress', 'config': {**CFG, 'webSearch': True, 'webThreshold': 2.0}})
    assert not r['trace']['webUsed']


def test_no_llm_uses_extractive_and_empathy(ix):
    assert pipeline.answer(ix, {'text': 'How can I manage stress before my exam?', 'config': CFG})['answerType'] == 'extractive'
    r = pipeline.answer(ix, {'text': 'my friend is ignoring me and I feel sad', 'config': {**CFG, 'minScore': 0.99}})
    assert r['answerType'] == 'fallback' and r['intent'] == 'support_conversation'


def test_guard_helpers():
    assert guard.ok('Try a short walk.') and not guard.ok('You have depression.') and not guard.ok('x ' * 300)
    clean, used = guard.finalize('Walk daily [L1] and rest [L9].', [{'id': 'L1'}])
    assert clean == 'Walk daily and rest.' and used == [{'id': 'L1'}]


def test_memory_without_llm():
    h = [{'role': 'user', 'text': 'ok bye, thanks'}]
    assert memory.analyze_turn(h)['episodeEnded'] and memory.analyze_turn([{'role': 'user', 'text': 'hello'}])['mood'] is None
    r = memory.reflect_episode([{'role': 'user', 'text': 'exam stress is high and I cannot sleep'}], [{'v': 2}, {'v': 3}], [], {'summary': 'Old.'}, [], 'en')
    assert 'stress' in r['episode']['topics'] and r['episode']['moodAvg'] == 2.5 and r['memory']['episodes'] == 1 and r['memory']['topics']['stress'] == 1


def test_patterns_and_scrub():
    eps = [{'topics': ['stress'], 'moodAvg': 3.5}, {'topics': ['stress'], 'moodAvg': 3.0}]
    p = memory.detect_patterns(eps, {'topics': ['stress'], 'moodAvg': 2.4})
    assert any('stress' in x for x in p) and any('lower' in x for x in p)
    assert memory.scrub('mail me at a@b.com or +91 98765 43210 now') == 'mail me at  or  now'


def test_memory_with_llm(monkeypatch):
    def fake_json(system, user, fast=True, max_tokens=500):
        if 'analyse the last turns' in system:
            return {'mood': {'valence': 2, 'stress': 4, 'emotions': ['worried']}, 'reflection': 'Student felt worried; email x@y.com', 'episodeEnded': False, 'confidence': 0.8}
        return None
    monkeypatch.setattr(llm, 'enabled', lambda: True)
    monkeypatch.setattr(llm, 'complete_json', fake_json)
    r = memory.analyze_turn([{'role': 'user', 'text': 'I am worried'}])
    assert r['mood']['valence'] == 2 and 'x@y.com' not in r['reflection'] and r['confidence'] == 0.8


def test_llm_json_parse():
    assert llm.parse_json('here: {"a": 1} ok') == {'a': 1} and llm.parse_json('nope') is None


def test_gemini_default_model_and_api_key_header(monkeypatch):
    class Response:
        def raise_for_status(self):
            pass

        def json(self):
            return {'candidates': [{'content': {'parts': [{'text': 'ok'}]}}]}

    class Client:
        def post(self, url, **kwargs):
            self.url = url
            self.kwargs = kwargs
            return Response()

    client = Client()
    monkeypatch.setattr(llm.settings, 'llm_provider', 'gemini')
    monkeypatch.setattr(llm.settings, 'llm_model', '')
    monkeypatch.setattr(llm.settings, 'llm_api_key', 'test-gemini')
    monkeypatch.setattr(llm, 'client', lambda: client)

    assert llm.model() == 'gemini-3.6-flash'
    assert llm._complete_gemini('', [{'role': 'user', 'content': 'hello'}], 10, 0) == 'ok'
    assert client.url.endswith('/models/gemini-3.6-flash:generateContent')
    assert 'test-gemini' not in client.url
    assert client.kwargs['headers']['x-goog-api-key'] == 'test-gemini'


def test_gemini_retries_transient_server_errors(monkeypatch):
    class Client:
        calls = 0

        def post(self, url, **kwargs):
            self.calls += 1
            request = httpx.Request('POST', url)
            if self.calls < 3:
                return httpx.Response(503, request=request)
            return httpx.Response(
                200,
                json={'candidates': [{'content': {'parts': [{'text': 'ok'}]}}]},
                request=request,
            )

    client = Client()
    delays = []
    monkeypatch.setattr(llm.settings, 'llm_api_key', 'test-gemini')
    monkeypatch.setattr(llm, 'client', lambda: client)
    monkeypatch.setattr(llm.time, 'sleep', delays.append)

    result = llm._complete_gemini(
        '', [{'role': 'user', 'content': 'hello'}], 10, 0
    )

    assert result == 'ok'
    assert client.calls == 3
    assert delays == [0.5, 1.0]


def test_agent_unavailable_returns_none(ix, monkeypatch):
    monkeypatch.setattr(llm, 'enabled', lambda: True)
    monkeypatch.setattr(llm, 'complete', lambda *a, **k: None)
    assert agent.run(ix, {'history': []}, 'en', 'how to sleep better', CFG) is None
