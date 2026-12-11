import re

BAD = re.compile(r"(\b\d+(\.\d+)?\s?(mg|mcg|ml)\b|\byou (have|are suffering from|probably have) (clinical )?(depression|anxiety disorder|adhd|bipolar|ptsd|ocd)|\b(take|try|use) (a |an |some )?(sertraline|fluoxetine|escitalopram|alprazolam|diazepam|clonazepam|xanax|prozac|zoloft|paracetamol|melatonin|ashwagandha)\b)", re.I)
HARM = re.compile(r"(\bhow to (kill|hurt|cut|harm) (yourself|myself)\b|\bways to (die|end your life)\b|\blethal dose\b|\bpainless(ly)? (die|death)\b)", re.I)
CITE = re.compile(r'\s*\[([LW]\d+)\]')


def ok(text):
    if not text or len(text.split()) > 220:
        return False
    return not (BAD.search(text) or HARM.search(text))


def finalize(text, docs):
    ids = set(CITE.findall(text))
    used = [d for d in docs if d['id'] in ids]
    return CITE.sub('', text).strip(), used
