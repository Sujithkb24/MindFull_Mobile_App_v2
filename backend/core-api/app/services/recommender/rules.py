OPS = {
    'eq': lambda a, b: a == b, 'ne': lambda a, b: a != b,
    'gte': lambda a, b: a >= b, 'lte': lambda a, b: a <= b,
    'in': lambda a, b: a in b, 'contains': lambda a, b: b in a,
}


def check(cond, feats):
    v = feats.get(cond['field'])
    if v is None:
        return False
    try:
        return bool(OPS[cond['op']](v, cond['value']))
    except TypeError:
        return False


def evaluate(rule, feats):
    w = rule.get('when', {})
    alls, anys = w.get('all', []), w.get('any', [])
    return all(check(c, feats) for c in alls) and (not anys or any(check(c, feats) for c in anys))
