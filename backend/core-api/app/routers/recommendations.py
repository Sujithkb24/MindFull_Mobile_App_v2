from fastapi import APIRouter, Depends

from ..core.deps import rate
from ..core.errors import AppError
from ..core.firebase import get_db
from ..core.security import student
from ..core.store import getd
from ..core.utils import now, ok
from ..schemas import RecPatch, RecRefresh, RecVoiceSearch
from ..services.recommender.external import (
    ProviderResponseError,
    _MissingConfiguration,
    build_recommendations,
    extract_search_topic,
)

router = APIRouter(tags=["recommendations"])
ST = Depends(student())


@router.get(
    "/recommendations",
    dependencies=[Depends(rate("external_recommendations", 8, 86400))],
)
async def feed(q: str | None = None, u=ST, db=Depends(get_db)):
    return ok(await build_recommendations(db, u["uid"], q))


@router.post(
    "/recommendations/refresh",
    dependencies=[Depends(rate("external_recommendations", 8, 86400))],
)
async def refresh(body: RecRefresh | None = None, u=ST, db=Depends(get_db)):
    health_metrics = (
        body.health_metrics.model_dump(by_alias=True, exclude_none=True)
        if body and body.health_metrics
        else None
    )
    return ok(
        await build_recommendations(
            db,
            u["uid"],
            body.query if body else None,
            health_metrics,
        )
    )


@router.post(
    "/recommendations/voice-search",
    dependencies=[Depends(rate("external_recommendations", 8, 86400))],
)
async def voice_search(body: RecVoiceSearch, u=ST, db=Depends(get_db)):
    topic = await extract_search_topic(body.text)
    health_metrics = (
        body.health_metrics.model_dump(by_alias=True, exclude_none=True)
        if body.health_metrics
        else None
    )
    result = await build_recommendations(db, u["uid"], topic, health_metrics)
    result["extractedTopic"] = topic
    result["originalText"] = body.text
    return ok(result)


@router.patch("/recommendations/{rid}")
async def patch(rid: str, body: RecPatch, u=ST, db=Depends(get_db)):
    r = await getd(db, "recommendations", rid)
    if not r or r["studentId"] != u["uid"]:
        raise AppError(404, "not_found")
    await (
        db.collection("recommendations")
        .document(rid)
        .update({"status": body.status, "updatedAt": now()})
    )
    return ok({"id": rid, "status": body.status})
