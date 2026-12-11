import re

from .websearch import topics_in

Q_EN = re.compile(r"\b(how|what|why|when|which|where|can i|could i|should i|tips?|ways?|help me|explain|steps?|advice|suggest\w*|tell me|exercises?|techniques?|methods?)\b")
Q_SUB = ['कैसे', 'क्या', 'क्यों', 'कौन', 'उपाय', 'तरीक', 'सुझाव', 'सलाह', 'ಹೇಗೆ', 'ಏನು', 'ಯಾಕೆ', 'ಸಲಹೆ', 'ಮಾರ್ಗ', 'ಉಪಾಯ',
         'kaise', 'kya ', 'kyu ', 'kyun', 'tarika', 'upay', 'sujhav', 'hege', 'yaake', 'salahe']


def needs_knowledge(text, history, lang):
    t = text.lower().strip()
    if '?' in t or '？' in t or Q_EN.search(t) or any(p in t for p in Q_SUB):
        return True
    words = len(t.split())
    if topics_in(t) and words <= 3:
        return True
    if words <= 6 and history:
        last = next((h for h in reversed(history) if h.get('role') == 'bot'), None)
        return bool(last and last.get('answerType') in ('extractive', 'generated'))
    return False
