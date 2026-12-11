import secrets
from datetime import timedelta

from fastapi import APIRouter, Depends, Query
from google.cloud import firestore

from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.pagination import page
from ..core.security import student
from ..core.store import getd, listd, qry
from ..core.utils import now, ok, sha
from ..schemas import (
    ConsentUpdate,
    GuardianInvite,
    Onboarding,
    ParentConsentUpdate,
    ProfilePatch,
)
from ..services import chatmemory
from ..services.appconfig import get_config
from ..services.outbound import send_invite
from ..services.profiles import get_profile

router = APIRouter(tags=["students"])
ST, ST_ANY = Depends(student()), Depends(student(True))
SCOPES = {
    "screening",
    "mood",
    "activity",
    "games",
    "chatSummaries",
    "assessmentDetails",
    "chatMemory",
    "parentProgress",
    "parentCrisisAlerts",
}


@router.get("/students/me")
async def get_me(u=ST_ANY, db=Depends(get_db)):
    return ok({"user": u, "profile": await get_profile(db, u["uid"])})


@router.put("/students/me/onboarding")
async def onboarding(body: Onboarding, u=ST, db=Depends(get_db)):
    t = now()
    upd = {
        "goals": body.goals,
        "preferences": body.preferences.model_dump(by_alias=True),
        "activityGoals": body.activity_goals.model_dump(by_alias=True),
        "onboarding": {"completed": True, "completedAt": t, "version": 1},
        "updatedAt": t,
    }
    for k, f in (
        ("course", body.course),
        ("yearOfStudy", body.year_of_study),
        ("residence", body.residence),
    ):
        if f is not None:
            upd[k] = f
    if body.wellbeing is not None:
        upd["wellbeingCheckin"] = body.wellbeing.model_dump(by_alias=True, exclude_none=True)
    await db.collection("student_profiles").document(u["uid"]).update(upd)
    return ok({"onboarding": upd["onboarding"]})


@router.patch("/students/me/profile")
async def patch_profile(body: ProfilePatch, u=ST, db=Depends(get_db)):
    upd = body.model_dump(by_alias=True, exclude_none=True)
    if "preferences" in upd:
        upd = {
            **{k: v for k, v in upd.items() if k != "preferences"},
            **{f"preferences.{k}": v for k, v in upd["preferences"].items()},
        }
    if upd:
        await (
            db.collection("student_profiles")
            .document(u["uid"])
            .update({**upd, "updatedAt": now()})
        )
    return ok({"updated": list(upd)})


@router.post("/students/me/alias/regenerate")
async def regen_alias(u=ST, db=Depends(get_db)):
    from ..core.utils import new_alias

    a = new_alias()
    await (
        db.collection("users")
        .document(u["uid"])
        .update({"alias": a, "updatedAt": now()})
    )
    return ok({"alias": a})


@router.get("/consents/me")
async def get_consents(u=ST_ANY, db=Depends(get_db)):
    c = await getd(db, "consents", u["uid"])
    return ok(c)


@router.put("/consents/me")
async def put_consents(body: ConsentUpdate, u=ST, db=Depends(get_db)):
    bad = set(body.scopes) - SCOPES
    if bad:
        raise AppError(422, "unknown_scopes", details=sorted(bad))
    prof = await getd(db, "student_profiles", u["uid"]) or {}
    if prof.get("isMinor") and set(body.scopes) & {
        "parentProgress",
        "parentCrisisAlerts",
    }:
        raise AppError(422, "minor_parent_scopes_managed_by_guardian")
    cfg = await get_config(db)
    cur = (await getd(db, "consents", u["uid"]) or {}).get("scopes", {})
    t = now()
    batch = db.batch()
    for k, v in body.scopes.items():
        if cur.get(k) != v:
            batch.set(
                db.collection("consent_events").document(),
                {
                    "studentId": u["uid"],
                    "scope": k,
                    "granted": v,
                    "policyVersion": cfg["policyVersion"],
                    "source": "settings",
                    "at": t,
                },
            )
    batch.set(
        db.collection("consents").document(u["uid"]),
        {"scopes": body.scopes, "policyVersion": cfg["policyVersion"], "updatedAt": t},
        merge=True,
    )
    await batch.commit()
    if body.scopes.get("chatMemory") is False and cur.get("chatMemory"):
        await chatmemory.forget(db, u["uid"])
    return ok((await getd(db, "consents", u["uid"])))


@router.get("/consents/me/history")
async def consent_history(
    limit: int = Query(20, ge=1, le=100),
    cursor: str | None = None,
    u=ST,
    db=Depends(get_db),
):
    q = qry(db, "consent_events", ("studentId", "==", u["uid"])).order_by(
        "at", direction="DESCENDING"
    )
    items, nxt = await page(db, q, "consent_events", limit, cursor)
    return ok(items, nextCursor=nxt)


@router.put("/consents/me/parent")
async def parent_consent(body: ParentConsentUpdate, u=ST, db=Depends(get_db)):
    prof = await getd(db, "student_profiles", u["uid"]) or {}
    if prof.get("isMinor"):
        raise AppError(403, "minor_guardian_required")
    sc = {
        k: v
        for k, v in (
            ("parentProgress", body.parent_progress),
            ("parentCrisisAlerts", body.parent_crisis_alerts),
        )
        if v is not None
    }
    return await put_consents(ConsentUpdate(scopes=sc), u, db)


@router.get("/students/me/sharing-summary")
async def sharing_summary(u=ST, db=Depends(get_db)):
    cons = (await getd(db, "consents", u["uid"]) or {}).get("scopes", {})
    shared = [
        k
        for k in (
            "screening",
            "mood",
            "activity",
            "games",
            "chatSummaries",
            "assessmentDetails",
        )
        if cons.get(k)
    ]
    out = []
    for l in await listd(
        qry(
            db,
            "counsellor_links",
            ("studentId", "==", u["uid"]),
            ("status", "==", "active"),
        )
    ):
        cu, cp = (
            await getd(db, "users", l["counsellorId"]) or {},
            await getd(db, "counsellor_profiles", l["counsellorId"]) or {},
        )
        out.append(
            {
                "counsellor": {
                    "id": l["counsellorId"],
                    "name": cu.get("displayName"),
                    "title": cp.get("title"),
                },
                "identityRevealed": l.get("identityRevealed", False),
                "canSee": shared,
                "cannotSee": ["rawChatMessages", "moodNotes", "chatMemory"]
                + ([] if cons.get("assessmentDetails") else ["assessmentAnswers"]),
            }
        )
    parents = []
    for l in await listd(
        qry(
            db,
            "parent_links",
            ("studentId", "==", u["uid"]),
            ("status", "==", "active"),
        )
    ):
        parents.append(
            {
                "linkId": l["id"],
                "relation": l["relation"],
                "canSee": ["coarseWeeklySummary"]
                + (["crisisNotice"] if l["scopes"].get("crisisAlerts") else []),
            }
        )
    return ok({"counsellors": out, "parents": parents, "scopes": cons})


@router.post("/students/me/counsellor-link/end")
async def end_link(u=ST, db=Depends(get_db)):
    t, n = now(), 0
    for l in await listd(
        qry(
            db,
            "counsellor_links",
            ("studentId", "==", u["uid"]),
            ("status", "==", "active"),
        )
    ):
        await (
            db.collection("counsellor_links")
            .document(l["id"])
            .update(
                {"status": "ended", "endedAt": t, "endedBy": u["uid"], "updatedAt": t}
            )
        )
        await (
            db.collection("counsellor_profiles")
            .document(l["counsellorId"])
            .set({"activeStudentCount": firestore.Increment(-1)}, merge=True)
        )
        n += 1
    await (
        db.collection("student_profiles")
        .document(u["uid"])
        .update({"assignedCounsellorId": firestore.DELETE_FIELD})
    )
    return ok({"ended": n})


@router.post("/students/me/guardians/invite", status_code=201)
async def invite(body: GuardianInvite, u=ST_ANY, db=Depends(get_db)):
    if not body.phone and not body.email:
        raise AppError(422, "contact_required")
    cfg = await get_config(db)
    code = secrets.token_urlsafe(6).replace("-", "x").replace("_", "y")[:8].upper()
    t = now()
    ref = db.collection("guardian_invites").document()
    await ref.set(
        {
            "studentId": u["uid"],
            "relation": body.relation,
            "contact": {
                k: v for k, v in (("phone", body.phone), ("email", body.email)) if v
            },
            "codeHash": sha(code),
            "expiresAt": t + timedelta(hours=cfg["guardianInviteTtlHours"]),
            "status": "sent",
            "attempts": 0,
            "createdAt": t,
        }
    )
    await send_invite(body.phone or body.email, code)
    from ..core.config import settings

    out = {
        "inviteId": ref.id,
        "expiresAt": t + timedelta(hours=cfg["guardianInviteTtlHours"]),
    }
    if settings.app_env == "local":
        out["devCode"] = code
    return ok(out)


@router.get("/students/me/guardians")
async def guardians(u=ST_ANY, db=Depends(get_db)):
    links = await listd(qry(db, "parent_links", ("studentId", "==", u["uid"])))
    inv = [
        {k: v for k, v in i.items() if k != "codeHash"}
        for i in await listd(qry(db, "guardian_invites", ("studentId", "==", u["uid"])))
    ]
    return ok(
        {
            "links": links,
            "invites": inv,
            "guardianConsent": await getd(db, "guardian_consents", u["uid"]),
        }
    )


@router.delete("/students/me/guardians/{link_id}")
async def revoke_guardian(link_id: str, u=ST, db=Depends(get_db)):
    l = await getd(db, "parent_links", link_id)
    if not l or l["studentId"] != u["uid"]:
        raise AppError(404, "not_found")
    prof = await getd(db, "student_profiles", u["uid"]) or {}
    if prof.get("isMinor") and prof.get("guardianRequired"):
        raise AppError(403, "minor_guardian_required")
    await (
        db.collection("parent_links")
        .document(link_id)
        .update(
            {
                "status": "revoked",
                "revokedAt": now(),
                "revokedBy": u["uid"],
                "updatedAt": now(),
            }
        )
    )
    return ok({"revoked": True})
