def rank(resources, tag_weights, seen_ids, prefs, limit=6):
    scored = []
    for r in resources:
        s = sum(tag_weights.get(t, 0) for t in r.get('tags', []))
        if r['type'] in prefs.get('contentTypes', []):
            s += 1.0
        if r['language'] in prefs.get('languages', []):
            s += 1.0
        if r['id'] in seen_ids:
            s -= 5.0
        scored.append((s, r))
    scored.sort(key=lambda x: -x[0])
    picked, per = [], {}
    for s, r in scored:
        if per.get(r['type'], 0) < 2 and s > 0:
            picked.append((s, r))
            per[r['type']] = per.get(r['type'], 0) + 1
        if len(picked) == limit:
            break
    return picked
