import logging
from datetime import timedelta
from zoneinfo import ZoneInfo

from ..core.firebase import get_db
from ..core.store import getd, listd, qry
from ..core.utils import age_group, now, tz_today
from . import assignment
from .appconfig import get_config
from .crisis import escalate_alert
from .erasure import build_export, erase_user
from .i18n import tr
from .insights import daily_insights
from .notifications import notify
from .profiles import get_profile

log = logging.getLogger("mindfull.jobs")


async def enqueue_delayed(db, type_, payload, delay_s):
    t = now()
    await db.collection("delayed_tasks").add(
        {
            "type": type_,
            "payload": payload,
            "dueAt": t + timedelta(seconds=delay_s),
            "done": False,
            "createdAt": t,
        }
    )


async def run_due_tasks(db=None):
    db = db or get_db()
    n = 0
    for t in await listd(qry(db, "delayed_tasks", ("done", "==", False))):
        if t["dueAt"] > now():
            continue
        await db.collection("delayed_tasks").document(t["id"]).update({"done": True})
        if t["type"] == "escalate_alert":
            await escalate_alert(db, t["payload"]["alertId"])
        elif t["type"] == "export_user":
            await build_export(db, t["payload"]["uid"])
        n += 1
    return n


async def students(db):
    return [
        u
        for u in await listd(
            qry(db, "users", ("role", "==", "student"), ("status", "==", "active"))
        )
    ]


async def job_daily_insights(db=None):
    db = db or get_db()
    n = 0
    for u in await students(db):
        if await daily_insights(db, u["id"]):
            n += 1
    return n


async def job_appointment_reminders(db=None):
    db = db or get_db()
    t, c = now(), 0
    for a in await listd(
        qry(
            db,
            "appointments",
            ("startAt", ">", now()),
            ("startAt", "<=", now() + timedelta(hours=24)),
        )
    ):
        if a["status"] != "scheduled":
            continue
        rem = a.get("reminders", {})
        left = a["startAt"] - t
        key = "h1" if left <= timedelta(hours=1) else "h24"
        if rem.get(key):
            continue
        for uid in (a["studentId"], a["counsellorId"]):
            u = await getd(db, "users", uid) or {}
            lang = u.get("locale", "en")
            hhmm = (
                a["startAt"]
                .astimezone(ZoneInfo(u.get("timezone", "Asia/Kolkata")))
                .strftime("%H:%M")
            )
            await notify(
                db,
                uid,
                "appointment_reminder",
                "MindFull",
                tr("reminder_1h" if key == "h1" else "reminder_24h", lang, time=hhmm),
                {"appointmentId": a["id"]},
                urgent=(key == "h1"),
            )
        await (
            db.collection("appointments")
            .document(a["id"])
            .update({f"reminders.{key}": True, "updatedAt": t})
        )
        c += 1
    return c


async def job_nudges(db=None):
    db = db or get_db()
    c, t = 0, now()
    for u in await students(db):
        p = await getd(db, "student_profiles", u["id"]) or {}
        pref = p.get("preferences", {})
        if not pref.get("notificationsEnabled", True):
            continue
        local = t.astimezone(ZoneInfo(u.get("timezone", "Asia/Kolkata")))
        h, m = map(int, pref.get("reminderTime", "21:00").split(":"))
        diff = (local.hour * 60 + local.minute) - (h * 60 + m)
        if not 0 <= diff < 15:
            continue
        last = [
            x
            for x in await listd(
                qry(
                    db,
                    "notifications",
                    ("userId", "==", u["id"]),
                    ("type", "==", "nudge"),
                )
            )
        ]
        if any(x["createdAt"] > t - timedelta(hours=24) for x in last):
            continue
        await notify(
            db,
            u["id"],
            "nudge",
            "MindFull",
            tr("nudge_body", u.get("locale", "en")),
            {"deepLink": "/mood"},
        )
        c += 1
    return c


async def job_expire_requests(db=None):
    db = db or get_db()
    c = 0
    for r in await listd(qry(db, "counselling_requests", ("status", "==", "pending"))):
        if r["createdAt"] < now() - timedelta(days=7):
            if r.get("assignedCounsellorId"):
                await assignment.release_pending(db, r["assignedCounsellorId"])
            await (
                db.collection("counselling_requests")
                .document(r["id"])
                .update({"status": "expired", "updatedAt": now()})
            )
            u = await getd(db, "users", r["studentId"]) or {}
            await notify(
                db,
                r["studentId"],
                "request_update",
                "MindFull",
                tr("request_expired", u.get("locale", "en")),
                {"requestId": r["id"]},
            )
            c += 1
    return c


async def job_process_deletions(db=None):
    db = db or get_db()
    c = 0
    for u in await listd(qry(db, "users", ("status", "==", "deletion_pending"))):
        if u.get("deletionAt") and u["deletionAt"] <= now():
            await erase_user(db, u["id"])
            c += 1
    return c


async def job_assignment_sweeper(db=None):
    return await assignment.sweep(db or get_db())


async def job_age_transition(db=None):
    db = db or get_db()
    _today, c = tz_today(), 0
    for p in await listd(qry(db, "student_profiles", ("isMinor", "==", True))):
        full = await get_profile(db, p["id"], public=False)
        if not full or full["age"] is None or full["age"] < 18:
            continue
        u = await getd(db, "users", p["id"]) or {}
        await (
            db.collection("student_profiles")
            .document(p["id"])
            .update(
                {
                    "isMinor": False,
                    "guardianRequired": False,
                    "ageGroup": age_group(full["age"]),
                    "updatedAt": now(),
                }
            )
        )
        upd = {"updatedAt": now()}
        if u.get("status") == "pending_guardian_consent":
            upd["status"] = "active"
        await db.collection("users").document(p["id"]).update(upd)
        await (
            db.collection("consents")
            .document(p["id"])
            .set(
                {
                    "scopes": {"parentProgress": False, "parentCrisisAlerts": False},
                    "updatedAt": now(),
                },
                merge=True,
            )
        )
        await notify(
            db,
            p["id"],
            "insight",
            "MindFull",
            tr("turned18_student", u.get("locale", "en")),
            urgent=True,
        )
        for l in await listd(
            qry(
                db,
                "parent_links",
                ("studentId", "==", p["id"]),
                ("status", "==", "active"),
            )
        ):
            pp = await getd(db, "parent_profiles", l["parentId"]) or {}
            await notify(
                db,
                l["parentId"],
                "parent_weekly",
                "MindFull",
                tr("turned18_parent", pp.get("preferredLanguage", "en")),
                urgent=True,
            )
        c += 1
    return c


def _avg(x):
    return sum(x) / len(x) if x else None


async def build_summary(db, sid, week_start, cfg):
    ws = week_start.isoformat()
    we = (week_start + timedelta(days=6)).isoformat()
    prev = (week_start - timedelta(days=7)).isoformat()
    inr = lambda x: ws <= x <= we
    moods = await listd(qry(db, "mood_logs", ("studentId", "==", sid)))
    cur = [m for m in moods if inr(m["date"])]
    pre = [m for m in moods if prev <= m["date"] < ws]
    games = [
        g
        for g in await listd(qry(db, "game_sessions", ("studentId", "==", sid)))
        if inr(g["startedAt"].date().isoformat())
    ]
    asm = [
        a
        for a in await listd(qry(db, "assessments", ("studentId", "==", sid)))
        if inr(a["submittedAt"].date().isoformat())
    ]
    health = [
        h
        for h in await listd(qry(db, "health_daily", ("studentId", "==", sid)))
        if inr(h["date"])
    ]
    prof = await getd(db, "student_profiles", sid) or {}
    g = prof.get("activityGoals", {"dailySteps": 6000, "sleepHours": 7.5})
    days = (
        {m["date"] for m in cur}
        | {x["startedAt"].date().isoformat() for x in games}
        | {a["submittedAt"].date().isoformat() for a in asm}
        | {h["date"] for h in health}
    )
    tcfg = cfg["parentTrend"]
    ca, pa = _avg([m["mood"] for m in cur]), _avg([m["mood"] for m in pre])
    trend = "steady"
    if ca is not None and len(cur) >= tcfg["minLogs"]:
        if ca <= tcfg["needsSupportMax"]:
            trend = "needs_support"
        elif pa is not None and ca - pa >= tcfg["improvingDelta"]:
            trend = "improving"
    links = await listd(
        qry(
            db, "counsellor_links", ("studentId", "==", sid), ("status", "==", "active")
        )
    )
    nxt = [
        a
        for a in await listd(
            qry(db, "appointments", ("studentId", "==", sid), ("startAt", ">", now()))
        )
        if a["status"] == "scheduled"
    ]
    doc = {
        "studentId": sid,
        "weekStart": ws,
        "engagement": {
            "daysActive": len(days),
            "moodLogs": len(cur),
            "breathingSessions": len(
                [x for x in games if x["gameType"] == "steady_breath"]
            ),
            "assessmentsCompleted": len(asm),
        },
        "habits": {
            "stepGoalDays": len(
                [h for h in health if h.get("steps", 0) >= g["dailySteps"]]
            ),
            "sleepGoalDays": len(
                [
                    h
                    for h in health
                    if h.get("sleep")
                    and h["sleep"]["totalMinutes"] >= g["sleepHours"] * 60
                ]
            ),
        },
        "trend": trend,
        "counselling": {"hasCounsellor": bool(links)},
        "computedAt": now(),
    }
    if nxt:
        doc["counselling"]["nextSessionAt"] = min(a["startAt"] for a in nxt)
    return doc


async def job_parent_weekly(db=None):
    db = db or get_db()
    cfg = await get_config(db)
    today = tz_today()
    ws = today - timedelta(days=today.weekday())
    c = 0
    for u in await students(db):
        prof = await getd(db, "student_profiles", u["id"]) or {}
        links = [
            l
            for l in await listd(
                qry(
                    db,
                    "parent_links",
                    ("studentId", "==", u["id"]),
                    ("status", "==", "active"),
                )
            )
            if l.get("scopes", {}).get("progressSummary")
        ]
        if not links:
            continue
        if not prof.get("isMinor"):
            cons = await getd(db, "consents", u["id"]) or {}
            if not cons.get("scopes", {}).get("parentProgress"):
                continue
        await (
            db.collection("parent_summaries")
            .document(f"{u['id']}_{ws.isoformat()}")
            .set(await build_summary(db, u["id"], ws, cfg))
        )
        for l in links:
            pp = await getd(db, "parent_profiles", l["parentId"]) or {}
            if pp.get("notificationPrefs", {}).get("weeklySummary", True):
                await notify(
                    db,
                    l["parentId"],
                    "parent_weekly",
                    "MindFull",
                    tr("parent_weekly_body", pp.get("preferredLanguage", "en")),
                    {"deepLink": "/progress"},
                )
        c += 1
    return c


async def job_index_health(db=None):
    from . import rag_client
    from ..core.config import settings

    try:
        r = await rag_client.client().get(f"{settings.rag_service_url}/ready")
        return r.json()
    except Exception as e:
        log.warning("rag not ready: %s", e)
        return {"ready": False}


async def job_chat_episodes(db=None):
    from . import chatmemory

    return await chatmemory.finalize_idle(db or get_db())


JOBS = {
    "chat-episodes": job_chat_episodes,
    "daily-insights": job_daily_insights,
    "appointment-reminders": job_appointment_reminders,
    "nudges": job_nudges,
    "expire-requests": job_expire_requests,
    "process-deletions": job_process_deletions,
    "assignment-sweeper": job_assignment_sweeper,
    "age-transition": job_age_transition,
    "parent-weekly-summary": job_parent_weekly,
    "index-health": job_index_health,
    "due-tasks": run_due_tasks,
}
