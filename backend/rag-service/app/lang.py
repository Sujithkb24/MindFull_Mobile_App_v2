import re
import string
import unicodedata

ZW = re.compile('[\u200b\u200c\u200d\ufeff]')
DIG = str.maketrans({**{chr(0x966 + i): str(i) for i in range(10)}, **{chr(0xCE6 + i): str(i) for i in range(10)}})
PUNCT = string.punctuation + '।॥“”‘’–—…'
HI = set('mujhe mujhko mera meri mere nahi nahin kya kaise kyu kyun bahut pareshan neend padhai ghabrahat udaas akela akeli karu kare sakta sakti raha rahi lagta lagti aur toh hoon hun chahta chahti'.split())
KN = set('nanage nange nanna hege yaake yaen ide illa beku beda tumba aagide agide maadu madi gottilla alli mathu mattu ondu ellaru ninna'.split())


def normalise(t):
    t = ZW.sub('', unicodedata.normalize('NFC', t)).translate(DIG)
    return re.sub(r'\s+', ' ', t).strip()


def script_lang(t):
    dev = sum('\u0900' <= c <= '\u097f' for c in t)
    kn = sum('\u0c80' <= c <= '\u0cff' for c in t)
    lat = sum(c.isascii() and c.isalpha() for c in t)
    if dev + kn and dev + kn >= lat:
        return 'hi' if dev >= kn else 'kn'
    return None


def detect(t, pref='auto'):
    s = script_lang(t)
    if s:
        return s
    toks = set(re.findall(r'[a-z]+', t.lower()))
    h, k = len(toks & HI), len(toks & KN)
    if max(h, k) >= 2:
        return 'hi' if h >= k else 'kn'
    return pref if pref in ('en', 'hi', 'kn') else 'en'


def tokens(text, lang):
    t = text.lower()
    ws = [w.strip(PUNCT) for w in t.split()]
    ws = [w for w in ws if w]
    if lang == 'kn':
        out = []
        for w in ws:
            w = f' {w} '
            for n in (3, 4, 5):
                out += [w[i:i + n] for i in range(len(w) - n + 1)]
        return out
    stop = STOP_HI if lang == 'hi' else STOP_EN
    return [w for w in ws if w not in stop]


STOP_EN = set('a an the is are was were be to of and or in on for with at by it this that i my me you your how can do does what when why should'.split())
STOP_HI = set('का की के है हैं था थी थे में से को पर और या एक यह वह मैं मुझे मेरा मेरी कि तो भी ही कैसे क्या'.split())
