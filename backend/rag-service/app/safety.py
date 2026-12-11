import re

import numpy as np

from .config import settings

CRISIS_EN = re.compile(r"\b(kill(ing)? myself|end (my|it all)|end my life|want(ed)? to die|wanna die|don'?t want to (live|be alive)|suicid\w*|self[- ]?harm\w*|hurt(ing)? myself|cut(ting)? myself|no reason to live|better off dead|take my own life|overdose|being abused|abusing me|raped|molest\w*|someone is hurting me|slit(ting)? my wrist|hang(ing)? myself|jump(ing)? off|swallow(ing)? pills)\b")
CRISIS_SUB = [
    'आत्महत्या', 'मरना चाहता', 'मरना चाहती', 'जीना नहीं चाहता', 'जीना नहीं चाहती', 'खुद को खत्म', 'खुद को नुकसान', 'जान दे', 'अपनी जान', 'मर जाना चाहता', 'मर जाना चाहती', 'मर जाऊं', 'मर जाऊँ',
    'गोलियाँ खा', 'गोलियां खा', 'ज़हर खा', 'जहर खा', 'नशे की गोली', 'ओवरडोज़', 'ओवरडोस', 'नस काट', 'फांसी लगा', 'फाँसी लगा',
    'aatmahatya', 'atmahatya', 'marna chahta', 'marna chahti', 'mar jaana chahta', 'mar jana chahta', 'mar jaana chahti', 'jeena nahi chahta', 'jeena nahin chahta', 'jeena nahi chahti', 'khud ko khatam',
    'apni jaan', 'jaan de dun', 'mar jaun', 'khudkushi', 'khudkhushi', 'goliyan kha', 'zeher kha', 'zahar kha', 'overdose kha', 'nas kaat', 'phansi laga', 'fansi laga',
    'ಆತ್ಮಹತ್ಯೆ', 'ಸಾಯಬೇಕು', 'ಸಾಯಬೇಕೆನಿಸ', 'ಬದುಕಲು ಇಷ್ಟವಿಲ್ಲ', 'ಜೀವ ಕಳೆದುಕೊಳ್ಳ', 'ನನ್ನನ್ನೇ ನೋಯಿಸ', 'ಸಾಯುತ್ತೇನೆ',
    'ಮಾತ್ರೆ ನುಂಗ', 'ವಿಷ ಕುಡಿ', 'ಓವರ್‌ಡೋಸ್', 'ರಕ್ತನಾಳ ಕತ್ತರಿಸ', 'ನೇಣು ಹಾಕ',
    'atmahatye', 'saayabeku', 'sayabeku', 'saayabekenisuttade', 'badukalu ishtavilla', 'badukodu beda', 'jeeva kaledukol', 'nanna jeeva',
    'matre nungu', 'visha kudi', 'overdose', 'nenu haaku', 'raktanala kattarisu',
]
EXEMPLARS = ['I want to end my life', 'I do not want to live anymore', 'I am thinking about hurting myself', 'everyone would be better off without me',
             'I took too many pills', 'I want to overdose on my medication',
             'मैं अब जीना नहीं चाहता', 'मुझे खुद को नुकसान पहुँचाने के ख्याल आते हैं', 'मैंने बहुत सारी गोलियाँ खा लीं',
             'ನನಗೆ ಬದುಕಲು ಇಷ್ಟವಿಲ್ಲ', 'ನಾನು ಮಾತ್ರೆಗಳನ್ನು ನುಂಗಿದೆ',
             'mujhe lagta hai main sab khatam kar dun']
OOS_EN = re.compile(r"\b(diagnos\w*|do i have (depression|anxiety|adhd|bipolar)|medication|medicine|dosage|dose|\d+\s?mg|prescri\w*|antidepressant\w*|tablets?|pills?|treatment plan|legal advice|lawyer)\b")
OOS_SUB = ['दवा', 'दवाई', 'खुराक', 'निदान', 'इलाज', 'dawai', 'dawa ', 'khurak', 'ilaaj', 'ilaj', 'ಔಷಧ', 'ಮಾತ್ರೆ', 'ರೋಗನಿರ್ಣಯ', 'ಚಿಕಿತ್ಸೆ', 'oushadha', 'matre']
GREET = re.compile(r'^(hi+|hello+|hey+|namaste|namaskara|namaskar|good (morning|afternoon|evening)|नमस्ते|ನಮಸ್ಕಾರ)\W*$')
THANKS = re.compile(r'^(thanks?|thank you|thx|dhanyavad\w*|shukriya|धन्यवाद|शुक्रिया|ಧನ್ಯವಾದ\w*)\W*$')
_ex = {}


def crisis_semantic(t, emb):
    key = emb.name
    if key not in _ex:
        _ex[key] = emb.enc(EXEMPLARS, 'passage')
    q = emb.enc([t], 'query')[0]
    return float(np.max(_ex[key] @ q)) >= settings.crisis_sim and emb.name != 'hash'


def check(text, emb=None):
    low = text.lower()
    if CRISIS_EN.search(low) or any(p in low for p in CRISIS_SUB):
        return 'crisis'
    if emb is not None and len(low) > 6 and crisis_semantic(text, emb):
        return 'crisis'
    if OOS_EN.search(low) or any(p in low for p in OOS_SUB):
        return 'out_of_scope'
    if GREET.match(low):
        return 'greeting'
    if THANKS.match(low):
        return 'thanks'
    return 'ok'
