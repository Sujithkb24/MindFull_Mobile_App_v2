from .utils import d, dec_cursor, enc_cursor


async def page(db, q, coll, limit=20, cursor=None):
    limit = min(max(limit, 1), 100)
    if cursor:
        cid = dec_cursor(cursor)
        if isinstance(cid, str):
            s = await db.collection(coll).document(cid).get()
            if s.exists:
                q = q.start_after(s)
    snaps = [s async for s in q.limit(limit + 1).stream()]
    nxt = enc_cursor(snaps[limit - 1].id) if len(snaps) > limit else None
    return [d(s) for s in snaps[:limit]], nxt


def mem_page(items, limit=20, cursor=None):
    limit = min(max(limit, 1), 100)
    off = dec_cursor(cursor) if cursor else 0
    off = off if isinstance(off, int) and off >= 0 else 0
    nxt = enc_cursor(off + limit) if len(items) > off + limit else None
    return items[off:off + limit], nxt
