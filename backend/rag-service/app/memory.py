import re

from . import llm
from .websearch import kb_topics, topics_in

FAREWELL = re.compile(r"\b(bye|goodbye|good ?night|see you|that'?s all|talk (to you )?later|ttyl|thanks,? that helps)\b|अलविदा|शुभ रात्रि|बाय|ಬೈ|ಶುಭ ರಾತ್ರಿ|ಧನ್ಯವಾದ.*ಸಾಕು")
PII = re.compile(r'(\S+@\S+\.\S+|\+?\d[\d\s\-]{8,}\d|https?://\S+)')
MAX_SUMMARY, MAX_ITEMS = 600, 8

SYS_TURN = ('You analyse the last turns of a wellbeing chat for the student\'s own private journal. Return only JSON: '
            '{"mood":{"valence":1-5 (1 very low, 5 very good),"stress":1-5,"emotions":["up to 3 single words"]},'
            '"reflection":"one short third-person sentence about what the student experienced or tried; no names or contact details",'
            '"episodeEnded":true only if the topic has naturally concluded,"confidence":0-1}. Do not diagnose.')
SYS_EPISODE = ('Summarise a finished wellbeing chat episode for the student\'s private memory. Return only JSON: '
               '{"summary":"max 350 characters, third person, no names, contact details, diagnoses or crisis details","topics":["max 4 single words"],'
               '"struggles":["max 3 short phrases"],"helpful":["max 3 short coping strategies the student found useful or liked"]}')
SYS_MEMORY = ('Update a student\'s long-term wellbeing memory. Return only JSON: {"summary":"max 550 characters combining old memory and the new episode, '
              'keeping only useful continuity such as recurring stressors, coping strategies that worked and preferences","facts":["max 8 short preferences or stable facts"]}. '
              'Never store names, contact details, diagnoses, medication or crisis details.')


def scrub(s, n=200):
    return PII.sub('', str(s or '')).strip()[:n]


def _int(v, lo, hi):
    try:
        return max(lo, min(hi, int(v)))
    except (TypeError, ValueError):
        return None


def _convo(turns, n=400):
    return '\n'.join(f"{'Student' if t['role'] == 'user' else 'Assistant'}: {t['text'][:n]}" for t in turns)


def analyze_turn(history, lang='en'):
    last = next((h['text'] for h in reversed(history) if h['role'] == 'user'), '')
    base = {'mood': None, 'reflection': None, 'episodeEnded': bool(FAREWELL.search(last.lower())), 'confidence': 0.0}
    if not llm.enabled():
        return base
    j = llm.complete_json(SYS_TURN, _convo(history[-6:]), fast=True, max_tokens=300)
    if not isinstance(j, dict):
        return base
    mood, m = None, j.get('mood')
    if isinstance(m, dict) and _int(m.get('valence'), 1, 5):
        mood = {'valence': _int(m['valence'], 1, 5), 'stress': _int(m.get('stress'), 1, 5),
                'emotions': [scrub(e, 20) for e in (m.get('emotions') or [])[:3] if isinstance(e, str)]}
    try:
        conf = max(0.0, min(1.0, float(j.get('confidence', 0))))
    except (TypeError, ValueError):
        conf = 0.0
    return {'mood': mood, 'reflection': scrub(j.get('reflection')) or None, 'episodeEnded': bool(j.get('episodeEnded')) or base['episodeEnded'], 'confidence': conf}


def summarize_episode(turns, mood_samples, reflections, lang='en'):
    user_text = ' '.join(t['text'] for t in turns if t['role'] == 'user')
    topics = list(dict.fromkeys(topics_in(user_text)))[:4]
    vals = [m['v'] for m in mood_samples if m.get('v')]
    out = {'summary': f"Talked about {', '.join(topics)}." if topics else 'General check-in.', 'topics': topics, 'struggles': [], 'helpful': [],
           'moodAvg': round(sum(vals) / len(vals), 2) if vals else None}
    j = llm.complete_json(SYS_EPISODE, _convo(turns[-30:], 300) + ('\nReflections: ' + ' | '.join(reflections[-5:]) if reflections else ''), fast=True, max_tokens=500) if llm.enabled() else None
    if isinstance(j, dict) and j.get('summary'):
        out['summary'] = scrub(j['summary'], 400)
        out['topics'] = [scrub(x, 20) for x in (j.get('topics') or [])[:4] if isinstance(x, str)] or topics
        out['struggles'] = [scrub(x, 60) for x in (j.get('struggles') or [])[:3] if isinstance(x, str)]
        out['helpful'] = [scrub(x, 60) for x in (j.get('helpful') or [])[:3] if isinstance(x, str)]
    return out


def detect_patterns(episodes, current):
    eps = [*episodes[-4:], current]
    counts = {}
    for e in eps:
        for t in set(e.get('topics') or []):
            counts[t] = counts.get(t, 0) + 1
    out = [f'Topic comes up repeatedly: {t}' for t, c in sorted(counts.items(), key=lambda x: -x[1]) if c >= 3][:3]
    moods = [e['moodAvg'] for e in eps if e.get('moodAvg')]
    if len(moods) >= 3:
        d = (moods[-1] - moods[0]) / (len(moods) - 1)
        if d <= -0.3:
            out.append('Mood has been trending lower across recent chats')
        elif d >= 0.3:
            out.append('Mood has been trending higher across recent chats')
    helpful = {}
    for e in eps:
        for h in e.get('helpful') or []:
            helpful[h] = helpful.get(h, 0) + 1
    out += [f'Often finds this helpful: {h}' for h, c in helpful.items() if c >= 2][:2]
    return out[:6]


def consolidate(memory, episode, patterns, lang='en'):
    memory = memory or {}
    topics = dict(memory.get('topics') or {})
    for t in episode.get('topics') or []:
        topics[t] = topics.get(t, 0) + 1
    topics = dict(sorted(topics.items(), key=lambda x: -x[1])[:MAX_ITEMS])
    facts = list(memory.get('facts') or [])
    summary = ((memory.get('summary') or '') + ' ' + (episode.get('summary') or '')).strip()
    if len(summary) > MAX_SUMMARY:
        summary = summary[-MAX_SUMMARY:]
        cut = summary.find('. ')
        summary = summary[cut + 2:] if 0 <= cut < 150 else summary
    if llm.enabled():
        j = llm.complete_json(SYS_MEMORY, f"Old memory: {memory.get('summary') or 'none'}\nOld preferences: {'; '.join(facts) or 'none'}\nNew episode: {episode.get('summary')}\n"
                              f"Helpful strategies: {'; '.join(episode.get('helpful') or []) or 'none'}", fast=True, max_tokens=500)
        if isinstance(j, dict) and j.get('summary'):
            summary = scrub(j['summary'], MAX_SUMMARY)
            facts = [scrub(x, 120) for x in (j.get('facts') or [])[:MAX_ITEMS] if isinstance(x, str)] or facts
    return {'summary': summary, 'topics': topics, 'patterns': [scrub(p, 120) for p in patterns][:6], 'facts': facts[:MAX_ITEMS],
            'episodes': int(memory.get('episodes') or 0) + 1, 'kbTopics': kb_topics(' '.join(topics))}


def reflect_episode(turns, mood_samples, reflections, memory, recent, lang='en'):
    ep = summarize_episode(turns, mood_samples, reflections, lang)
    patterns = detect_patterns(recent, ep)
    return {'episode': ep, 'patterns': patterns, 'memory': consolidate(memory, ep, patterns, lang)}
