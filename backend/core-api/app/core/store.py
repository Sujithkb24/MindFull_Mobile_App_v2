from google.cloud.firestore_v1.base_query import FieldFilter

from .utils import d


def qry(db, coll, *conds):
    q = db.collection(coll)
    for f, o, v in conds:
        q = q.where(filter=FieldFilter(f, o, v))
    return q


async def getd(db, coll, id_):
    s = await db.collection(coll).document(id_).get()
    return d(s) if s.exists else None


async def listd(q):
    return [d(s) async for s in q.stream()]
