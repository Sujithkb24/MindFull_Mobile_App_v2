import time

from fastapi import APIRouter, Depends, Query

from ..core.deps import idem_get, idem_key, idem_put, rate
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import page
from ..core.security import student
from ..core.store import getd, listd, qry
from ..core.utils import now, ok
from ..schemas import SubmitAssessment
from ..services.crisis import raise_crisis, support_prompt
from ..services.i18n import tr
from ..services.profiles import get_profile
from ..services.scoring.engine import score_submission

router = APIRouter(tags=["assessments"])
ST = Depends(student())
_c = {"at": 0.0, "v": []}


async def instruments(db):
    if time.monotonic() - _c["at"] > 300:
        _c.update(
            at=time.monotonic(),
            v=await listd(qry(db, "assessment_instruments", ("active", "==", True))),
        )
    return _c["v"]


def localise(inst, lang):
    t = inst.get("translations", {}).get(lang, {})
    scale = t.get("scale", {})
    return {
        "instrumentId": inst["id"],
        "name": t.get("name", inst["name"]),
        "description": t.get("description", inst.get("description")),
        "disclaimer": t.get("disclaimer", inst.get("disclaimer")),
        "timeframe": t.get("timeframe", inst.get("timeframe")),
        "questionCount": len(inst["questions"]),
        "durationMin": max(1, round(len(inst["questions"]) * 0.4)),
        "responseScale": [
            {"value": r["value"], "label": scale.get(str(r["value"]), r["label"])}
            for r in inst["responseScale"]
        ],
        "questions": [
            {"id": q["id"], "text": t.get("questions", {}).get(q["id"], q["text"])}
            for q in inst["questions"]
        ],
    }


@router.get("/assessments/instruments")
async def list_instruments(
    lang: str | None = Query(None, pattern="^(en|hi|kn)$"), u=ST, db=Depends(get_db)
):
    age = (await get_profile(db, u["uid"]))["age"]
    out = [
        localise(i, lang or u["locale"])
        for i in await instruments(db)
        if i["minAge"] <= age <= i["maxAge"]
    ]
    return ok(
        [
            {k: v for k, v in i.items() if k not in ("questions", "responseScale")}
            for i in out
        ]
    )


@router.get("/assessments/instruments/{instrument_id}")
async def get_instrument(
    instrument_id: str,
    lang: str | None = Query(None, pattern="^(en|hi|kn)$"),
    u=ST,
    db=Depends(get_db),
):
    inst = next((i for i in await instruments(db) if i["id"] == instrument_id), None)
    if not inst:
        raise AppError(404, "not_found")
    age = (await get_profile(db, u["uid"]))["age"]
    if not inst["minAge"] <= age <= inst["maxAge"]:
        raise AppError(403, "instrument_not_available")
    return ok(localise(inst, lang or u["locale"]))


@router.post(
    "/assessments/submissions",
    status_code=201,
    dependencies=[Depends(rate("assess", 10, 3600))],
)
async def submit(
    body: SubmitAssessment, key=Depends(idem_key), u=ST, db=Depends(get_db)
):
    prev = await idem_get(db, u["uid"], key)
    if prev:
        return prev
    inst = next(
        (i for i in await instruments(db) if i["id"] == body.instrument_id), None
    )
    if not inst:
        raise AppError(404, "not_found")
    age = (await get_profile(db, u["uid"]))["age"]
    if not inst["minAge"] <= age <= inst["maxAge"]:
        raise AppError(403, "instrument_not_available")
    res = score_submission(inst, body.answers)
    lang = body.language or u["locale"]
    t = now()
    aref = db.collection("assessments").document()
    wb = db.batch()
    wb.set(
        aref,
        {
            "studentId": u["uid"],
            "instrumentId": inst["id"],
            "instrumentVersion": inst["version"],
            "context": body.context,
            "language": lang,
            "answers": body.answers,
            "totalScore": res.total,
            "subscores": res.subscores,
            "band": {"key": res.band["key"], "label": res.band["label"]},
            "flags": res.flags,
            "idempotencyKey": key,
            "submittedAt": t,
            "createdAt": t,
        },
    )
    wb.set(
        db.collection("student_stats").document(u["uid"]),
        {
            "latest": {
                inst["id"]: {"band": res.band["key"], "score": res.total, "at": t}
            },
            "updatedAt": t,
        },
        merge=True,
    )
    await wb.commit()
    prompt = {"show": False}
    if res.flags:
        alert = await raise_crisis(
            db,
            u["uid"],
            "assessment",
            {"assessmentId": aref.id, "instrumentId": inst["id"], "flag": res.flags[0]},
            res.severity or "critical",
        )
        await aref.update({"alertId": alert})
        prompt = await support_prompt(db, res.severity or "critical", lang)
    interp = res.band.get("interpretation", {})
    text = (
        interp.get(lang)
        or interp.get("en")
        or tr("interp_default", lang, band=res.band["label"].lower())
    )
    out = ok(
        {
            "assessmentId": aref.id,
            "totalScore": res.total,
            "band": {"key": res.band["key"], "label": res.band["label"]},
            "flags": res.flags,
            "interpretation": f"{text} {tr('disclaimer', lang)}",
            "recommendations": {"status": "on_demand"},
            "supportPrompt": prompt,
        }
    )
    await idem_put(db, u["uid"], key, "assessments.submit", out, 201)
    return out


def public(a):
    return {k: v for k, v in a.items() if k != "idempotencyKey"}


@router.get("/assessments/submissions")
async def history(
    instrument_id: str | None = Query(None, alias="instrumentId"),
    limit: int = Query(20, ge=1, le=100),
    cursor: str | None = None,
    u=ST,
    db=Depends(get_db),
):
    conds = [("studentId", "==", u["uid"])] + (
        [("instrumentId", "==", instrument_id)] if instrument_id else []
    )
    items, nxt = await page(
        db,
        qry(db, "assessments", *conds).order_by("submittedAt", direction="DESCENDING"),
        "assessments",
        limit,
        cursor,
    )
    return ok([public(a) for a in items], nextCursor=nxt)


@router.get("/assessments/summary/latest")
async def latest(u=ST, db=Depends(get_db)):
    out = []
    for iid in (await getd(db, "student_stats", u["uid"]) or {}).get("latest", {}):
        q = (
            qry(
                db,
                "assessments",
                ("studentId", "==", u["uid"]),
                ("instrumentId", "==", iid),
            )
            .order_by("submittedAt", direction="DESCENDING")
            .limit(2)
        )
        rows = await listd(q)
        if rows:
            out.append(
                {
                    "instrumentId": iid,
                    "band": rows[0]["band"],
                    "totalScore": rows[0]["totalScore"],
                    "submittedAt": rows[0]["submittedAt"],
                    "change": rows[0]["totalScore"] - rows[1]["totalScore"]
                    if len(rows) > 1
                    else None,
                }
            )
    return ok(out)


@router.get("/assessments/submissions/{aid}")
async def one(aid: str, u=ST, db=Depends(get_db)):
    a = await getd(db, "assessments", aid)
    if not a or a["studentId"] != u["uid"]:
        raise AppError(404, "not_found")
    return ok(public(a))
