from dataclasses import dataclass, field

from ...core.errors import AppError

OPS = {'gte': lambda a, b: a >= b, 'lte': lambda a, b: a <= b, 'eq': lambda a, b: a == b,
       'gt': lambda a, b: a > b, 'lt': lambda a, b: a < b}


@dataclass
class ScoreResult:
    total: int
    band: dict
    flags: list = field(default_factory=list)
    severity: str | None = None
    subscores: dict | None = None


def score_submission(inst, answers):
    qs = inst['questions']
    ids = {q['id'] for q in qs}
    missing = [q['id'] for q in qs if q['id'] not in answers]
    if missing:
        raise AppError(422, 'missing_answers', details=missing)
    extra = [k for k in answers if k not in ids]
    if extra:
        raise AppError(422, 'unknown_questions', details=extra)
    allowed = {r['value'] for r in inst['responseScale']}
    if any(v not in allowed for v in answers.values()):
        raise AppError(422, 'invalid_answer_value')
    top = max(allowed)

    def val(q):
        return top - answers[q['id']] if q.get('reverse') else answers[q['id']]

    total = sum(val(q) for q in qs)
    sub = None
    if inst['scoring'].get('method') == 'subscale_sum':
        sub = {}
        for q in qs:
            sub[q.get('domain', 'all')] = sub.get(q.get('domain', 'all'), 0) + val(q)
    band = next((b for b in inst['scoring']['bands'] if b['min'] <= total <= b['max']), None)
    if band is None:
        raise AppError(422, 'score_out_of_range')
    hit = [r for r in inst.get('safetyRules', []) if OPS[r['op']](answers[r['questionId']], r['value'])]
    sev = 'critical' if any(r.get('severity') == 'critical' for r in hit) else ('high' if hit else None)
    return ScoreResult(total=total, band=band, flags=[r['flag'] for r in hit], severity=sev, subscores=sub)
