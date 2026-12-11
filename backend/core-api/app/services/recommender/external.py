import asyncio
import json
import logging
import re
import time
from datetime import timedelta
from urllib.parse import quote

import httpx

from ...core.config import settings
from ...core.store import getd, listd, qry
from ...core.utils import tz_today

logger = logging.getLogger(__name__)

_GOALS = {
    "reduce_stress": "stress relief relaxation",
    "sleep_better": "healthy sleep relaxing bedtime",
    "focus": "focus concentration study",
    "mindfulness": "mindfulness meditation",
    "stay_active": "gentle movement motivation",
}
_TAGS = {
    "exams": "exam stress study balance",
    "sleep": "sleep relaxation bedtime",
    "friends": "friendship connection",
    "family": "family wellbeing",
    "health": "healthy habits self care",
    "other": "everyday wellbeing",
}
_LANGUAGES = {"en": "English", "hi": "Hindi", "kn": "Kannada"}
_ALLOWED_GAMES = {"steady_breath", "calm_balance", "focus_garden"}
_GEMINI_RETRY_DELAYS = (0.5, 1.0)
_GEMINI_RETRYABLE_STATUSES = {500, 502, 503, 504}
_GEMINI_TOPIC_FALLBACK_STATUSES = _GEMINI_RETRYABLE_STATUSES | {429}
_SPOTIFY_TOKEN = ""
_SPOTIFY_TOKEN_EXPIRES = 0.0
_SPOTIFY_TOKEN_LOCK = asyncio.Lock()
_ID = re.compile(r"^[A-Za-z0-9_-]{1,80}$")


class ProviderResponseError(ValueError):
    pass


def _state(status: str, message: str, items: list | None = None) -> dict:
    return {"status": status, "message": message, "items": items or []}


def _safe_https_url(value) -> str | None:
    if not isinstance(value, str):
        return None
    try:
        url = httpx.URL(value)
    except (httpx.InvalidURL, ValueError):
        return None
    return value if url.scheme == "https" else None


def _clean_text(value, limit: int) -> str:
    if not isinstance(value, str):
        return ""
    return " ".join(value.split())[:limit]


async def _post_gemini(
    client: httpx.AsyncClient, url: str, body: dict
) -> httpx.Response:
    for attempt in range(len(_GEMINI_RETRY_DELAYS) + 1):
        response = await client.post(
            url,
            headers={"x-goog-api-key": settings.llm_api_key},
            json=body,
        )
        try:
            response.raise_for_status()
            return response
        except httpx.HTTPStatusError as error:
            if (
                error.response.status_code not in _GEMINI_RETRYABLE_STATUSES
                or attempt == len(_GEMINI_RETRY_DELAYS)
            ):
                raise
            delay = _GEMINI_RETRY_DELAYS[attempt]
            logger.warning(
                "Gemini returned HTTP %s; retrying in %.1f seconds (%s/%s)",
                error.response.status_code,
                delay,
                attempt + 1,
                len(_GEMINI_RETRY_DELAYS),
            )
            await asyncio.sleep(delay)
    raise RuntimeError("Gemini retry loop ended unexpectedly")


def _as_list(value) -> list:
    return value if isinstance(value, list) else []


def _personalization(
    profile: dict,
    mood_rows: list[dict],
    health_metrics: dict | None = None,
) -> dict:
    goals = [g for g in _as_list(profile.get("goals")) if g in _GOALS]
    preferences = profile.get("preferences") or {}
    content_types = [
        item
        for item in _as_list(
            preferences.get("contentTypes", preferences.get("content_types"))
        )
        if item in {"video", "audio", "book", "exercise"}
    ]
    languages = [
        item for item in _as_list(preferences.get("languages")) if item in _LANGUAGES
    ] or ["en"]
    today = tz_today()
    since = (today - timedelta(days=14)).isoformat()
    recent = [
        row
        for row in mood_rows
        if isinstance(row.get("date"), str)
        and since <= row["date"] <= today.isoformat()
    ]
    recent.sort(
        key=lambda row: (row.get("date", ""), str(row.get("loggedAt", ""))),
        reverse=True,
    )
    mood = None
    if recent:
        row = recent[0]
        mood = {
            "date": row["date"],
            "mood": row.get("mood"),
            "energy": row.get("energy"),
            "stress": row.get("stress"),
            "tags": [tag for tag in _as_list(row.get("tags")) if tag in _TAGS],
        }
    wellbeing = profile.get("wellbeingCheckin") or profile.get("wellbeing")
    result = {
        "goals": goals,
        "preferences": {"contentTypes": content_types, "languages": languages},
        "mood": mood,
    }
    if isinstance(wellbeing, dict) and wellbeing:
        result["wellbeing"] = wellbeing
    if health_metrics:
        result["healthMetrics"] = health_metrics
    return result


def _query_terms(context: dict, category: str) -> str:
    goals = context["goals"]
    mood = context["mood"] or {}
    tags = mood.get("tags") or []
    terms = [category]
    if goals:
        terms.append(_GOALS[goals[0]])
    if tags:
        terms.append(_TAGS[tags[0]])
    if mood.get("stress", 0) >= 4 or mood.get("mood", 5) <= 2:
        terms.append("gentle calming")
    return " ".join(terms)


def _fallback_activities(context: dict, query: str | None = None) -> list[dict]:
    goals = set(context.get("goals") or [])
    mood = context.get("mood") or {}
    wellbeing = context.get("wellbeing") or {}
    tags = set(mood.get("tags") or [])
    affectors = set(wellbeing.get("wellbeingAffectors") or [])
    feel_better = set(wellbeing.get("feelBetterActivities") or [])
    stress = mood.get("stress") or 0
    mood_score = mood.get("mood") or 3
    low_energy = wellbeing.get("energyLevel") in {"onb_q3_low_energy", "onb_q3_completely_drained"}
    poor_sleep = wellbeing.get("sleepQuality") in {"onb_q5_frequently_disturbed", "onb_q5_very_poor", "onb_q5_irregular"}
    anxious = wellbeing.get("moodLately") in {"onb_q1_anxious_worried", "onb_q1_stressed_overwhelmed", "onb_q1_emotionally_exhausted"}
    lonely = wellbeing.get("socialConnection") in {"onb_q8_little_disconnected", "onb_q8_very_lonely"}
    q = (query or "").lower()

    items: list[dict] = []

    def add(item):
        if len(items) < 3:
            items.append(item)

    if anxious or "reduce_stress" in goals or stress >= 4 or mood_score <= 2 or "stress" in q or "anxiety" in q:
        add({
            "id": "activity-1",
            "title": "2-minute reset breathing",
            "description": "A short breathing pause to help your body settle when things feel heavy.",
            "wellnessFocus": "mental",
            "durationMinutes": 2,
            "steps": [
                "Sit comfortably and relax your shoulders.",
                "Breathe in slowly for 4 counts.",
                "Breathe out slowly for 6 counts.",
                "Repeat for a few rounds and notice how you feel.",
            ],
            "appGame": "steady_breath",
        })

    if poor_sleep or "sleep_better" in goals or "sleep" in tags:
        add({
            "id": f"activity-{len(items)+1}",
            "title": "Wind-down before bed",
            "description": "A gentle routine to help your mind slow down before sleep.",
            "wellnessFocus": "mental",
            "durationMinutes": 10,
            "steps": [
                "Put your phone away or dim the screen.",
                "Do a light stretch or sit quietly for a minute.",
                "Write down one worry and one small thing for tomorrow.",
                "Take slow breaths until you feel a bit calmer.",
            ],
            "appGame": None,
        })

    if lonely or "friends" in tags or "family" in affectors or "onb_q6_loneliness" in affectors:
        add({
            "id": f"activity-{len(items)+1}",
            "title": "Small connection check-in",
            "description": "A simple way to feel a little more connected without pressure.",
            "wellnessFocus": "mental",
            "durationMinutes": 5,
            "steps": [
                "Think of one person you feel safe with.",
                "Send a short message like \"Hey, how are you?\" or share how your day went.",
                "If messaging feels hard, sit near someone you trust for a few minutes.",
            ],
            "appGame": None,
        })

    if low_energy or "stay_active" in goals or "onb_q10_walking" in feel_better or "onb_q10_exercise" in feel_better:
        add({
            "id": f"activity-{len(items)+1}",
            "title": "Easy mood walk",
            "description": "A light movement break to refresh your body and mind.",
            "wellnessFocus": "physical",
            "durationMinutes": 10,
            "steps": [
                "Walk at an easy pace indoors or outside.",
                "Notice 3 things you can see and 2 things you can hear.",
                "Slow down if you feel tired and sip some water after.",
            ],
            "appGame": None,
        })

    if "focus" in goals or "exams" in tags or "onb_q6_academic_work" in affectors:
        add({
            "id": f"activity-{len(items)+1}",
            "title": "One small focus block",
            "description": "A manageable task to reduce overwhelm and build momentum.",
            "wellnessFocus": "mental",
            "durationMinutes": 15,
            "steps": [
                "Pick one small task you can finish in 15 minutes.",
                "Put distractions away and set a timer.",
                "Work gently until the timer ends.",
                "Take a short break and appreciate the effort.",
            ],
            "appGame": "focus_garden",
        })

    if "onb_q10_music" in feel_better or "onb_q10_art" in feel_better or "onb_q10_reading" in feel_better:
        add({
            "id": f"activity-{len(items)+1}",
            "title": "Comfort activity break",
            "description": "Do something you enjoy to give your mind a soft reset.",
            "wellnessFocus": "mental",
            "durationMinutes": 10,
            "steps": [
                "Choose one comforting activity: music, reading, drawing, or a hobby.",
                "Give yourself 10 minutes without judging productivity.",
                "Notice one small thing that felt good afterward.",
            ],
            "appGame": None,
        })

    defaults = [
        {
            "id": f"activity-{len(items)+1}",
            "title": "Grounding with your senses",
            "description": "A quick grounding exercise to bring your attention to the present moment.",
            "wellnessFocus": "mental",
            "durationMinutes": 3,
            "steps": [
                "Name 5 things you can see.",
                "Name 4 things you can feel.",
                "Name 3 things you can hear.",
                "Take one slow breath before you continue your day.",
            ],
            "appGame": "calm_balance",
        },
        {
            "id": f"activity-{len(items)+1}",
            "title": "Gentle stretch break",
            "description": "Light movement to release tension and refresh your body.",
            "wellnessFocus": "physical",
            "durationMinutes": 5,
            "steps": [
                "Roll your shoulders slowly 5 times.",
                "Stretch your neck gently side to side.",
                "Stand up and stretch your arms overhead.",
                "Finish with 3 slow breaths.",
            ],
            "appGame": None,
        },
        {
            "id": f"activity-{len(items)+1}",
            "title": "Name what you need",
            "description": "A small reflection to understand what support would help right now.",
            "wellnessFocus": "mental",
            "durationMinutes": 5,
            "steps": [
                "Ask yourself: what feels hardest right now?",
                "Ask: what would help a little?",
                "Choose one tiny next step, like water, rest, or talking to someone.",
            ],
            "appGame": None,
        },
    ]
    for d in defaults:
        d["id"] = f"activity-{len(items)+1}"
        add(d)
    return items[:3]


async def _youtube(client: httpx.AsyncClient, context: dict, query: str | None = None) -> list[dict]:
    if not settings.youtube_api_key:
        raise _MissingConfiguration("YOUTUBE_API_KEY")
    language = context["preferences"]["languages"][0]
    q = query.strip() if query and query.strip() else _query_terms(context, "wellbeing video")
    response = await client.get(
        "https://www.googleapis.com/youtube/v3/search",
        params={
            "part": "snippet",
            "type": "video",
            "safeSearch": "moderate",
            "maxResults": 5,
            "relevanceLanguage": language,
            "q": q,
        },
        headers={"x-goog-api-key": settings.youtube_api_key},
    )
    response.raise_for_status()
    payload = response.json()
    if not isinstance(payload, dict) or not isinstance(payload.get("items", []), list):
        raise ProviderResponseError("Invalid YouTube response")
    items = []
    for result in payload.get("items", []):
        if not isinstance(result, dict):
            continue
        identifier = result.get("id") or {}
        snippet = result.get("snippet") or {}
        if not isinstance(identifier, dict) or not isinstance(snippet, dict):
            continue
        video_id = identifier.get("videoId")
        if not isinstance(video_id, str) or not re.fullmatch(
            r"[A-Za-z0-9_-]{11}", video_id
        ):
            continue
        thumbnails = snippet.get("thumbnails") or {}
        if not isinstance(thumbnails, dict):
            thumbnails = {}
        image = None
        for size in ("high", "medium", "default"):
            thumbnail = thumbnails.get(size)
            image = (
                _safe_https_url(thumbnail.get("url"))
                if isinstance(thumbnail, dict)
                else None
            )
            if image:
                break
        items.append(
            {
                "id": video_id,
                "title": _clean_text(snippet.get("title"), 160),
                "description": _clean_text(snippet.get("description"), 280),
                "thumbnailUrl": image,
                "url": f"https://www.youtube.com/watch?v={video_id}",
            }
        )
    return items


async def _spotify_token(client: httpx.AsyncClient) -> str:
    global _SPOTIFY_TOKEN, _SPOTIFY_TOKEN_EXPIRES
    if not settings.spotify_client_id or not settings.spotify_client_secret:
        raise _MissingConfiguration("SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET")
    async with _SPOTIFY_TOKEN_LOCK:
        if _SPOTIFY_TOKEN and _SPOTIFY_TOKEN_EXPIRES > time.monotonic() + 30:
            return _SPOTIFY_TOKEN
        response = await client.post(
            "https://accounts.spotify.com/api/token",
            data={"grant_type": "client_credentials"},
            auth=(settings.spotify_client_id, settings.spotify_client_secret),
        )
        response.raise_for_status()
        payload = response.json()
        token = payload.get("access_token") if isinstance(payload, dict) else None
        if not isinstance(token, str) or not token:
            raise ProviderResponseError("Missing Spotify access token")
        _SPOTIFY_TOKEN = token
        _SPOTIFY_TOKEN_EXPIRES = time.monotonic() + int(payload.get("expires_in", 3600))
        return token


async def _spotify(client: httpx.AsyncClient, context: dict, query: str | None = None) -> list[dict]:
    token = await _spotify_token(client)
    q = query.strip() if query and query.strip() else _query_terms(context, "calm music")
    response = await client.get(
        "https://api.spotify.com/v1/search",
        params={
            "q": q,
            "type": "track",
            "market": "IN",
            "limit": 5,
        },
        headers={"Authorization": f"Bearer {token}"},
    )
    response.raise_for_status()
    payload = response.json()
    tracks = (
        (payload.get("tracks") or {}).get("items")
        if isinstance(payload, dict)
        else None
    )
    if not isinstance(tracks, list):
        raise ProviderResponseError("Invalid Spotify response")
    items = []
    for track in tracks:
        if not isinstance(track, dict):
            continue
        track_id = track.get("id")
        if not isinstance(track_id, str) or not re.fullmatch(
            r"[A-Za-z0-9]{22}", track_id
        ):
            continue
        album = track.get("album") or {}
        if not isinstance(album, dict):
            album = {}
        images = _as_list(album.get("images"))
        image = next(
            (
                _safe_https_url(i.get("url"))
                for i in images
                if isinstance(i, dict) and _safe_https_url(i.get("url"))
            ),
            None,
        )
        artists = _as_list(track.get("artists"))
        items.append(
            {
                "id": track_id,
                "title": _clean_text(track.get("name"), 160),
                "artists": [
                    _clean_text(a.get("name"), 80)
                    for a in artists
                    if isinstance(a, dict) and a.get("name")
                ],
                "album": _clean_text(album.get("name"), 120),
                "imageUrl": image,
                "url": f"https://open.spotify.com/track/{track_id}",
            }
        )
    return items


async def _books(client: httpx.AsyncClient, context: dict, query: str | None = None) -> list[dict]:
    if not settings.google_books_api_key:
        raise _MissingConfiguration("GOOGLE_BOOKS_API_KEY")
    language = context["preferences"]["languages"][0]
    q = query.strip() if query and query.strip() else _query_terms(context, "wellbeing book")
    response = await client.get(
        "https://www.googleapis.com/books/v1/volumes",
        params={
            "q": q,
            "maxResults": 5,
            "printType": "books",
            "langRestrict": language,
            "orderBy": "relevance",
        },
        headers={"x-goog-api-key": settings.google_books_api_key},
    )
    response.raise_for_status()
    payload = response.json()
    if not isinstance(payload, dict) or not isinstance(payload.get("items", []), list):
        raise ProviderResponseError("Invalid Google Books response")
    items = []
    for result in payload.get("items", []):
        if not isinstance(result, dict):
            continue
        volume_id = result.get("id")
        info = result.get("volumeInfo") or {}
        if not isinstance(volume_id, str) or not _ID.fullmatch(volume_id):
            continue
        if not isinstance(info, dict):
            continue
        image_links = info.get("imageLinks") or {}
        image = (
            _safe_https_url(image_links.get("thumbnail"))
            if isinstance(image_links, dict)
            else None
        )
        authors = _as_list(info.get("authors"))
        items.append(
            {
                "id": volume_id,
                "title": _clean_text(info.get("title"), 160),
                "authors": [_clean_text(a, 80) for a in authors if isinstance(a, str)][
                    :3
                ],
                "description": _clean_text(info.get("description"), 320),
                "imageUrl": image,
                "url": f"https://books.google.com/books?id={quote(volume_id)}",
            }
        )
    return items


def _activity_schema() -> dict:
    return {
        "type": "OBJECT",
        "properties": {
            "activities": {
                "type": "ARRAY",
                "items": {
                    "type": "OBJECT",
                    "properties": {
                        "title": {"type": "STRING"},
                        "description": {"type": "STRING"},
                        "wellnessFocus": {
                            "type": "STRING",
                            "enum": ["mental", "physical"],
                        },
                        "durationMinutes": {"type": "INTEGER"},
                        "steps": {"type": "ARRAY", "items": {"type": "STRING"}},
                        "appGame": {
                            "type": "STRING",
                            "enum": [
                                "steady_breath",
                                "calm_balance",
                                "focus_garden",
                                "none",
                            ],
                        },
                    },
                    "required": [
                        "title",
                        "description",
                        "wellnessFocus",
                        "durationMinutes",
                        "steps",
                        "appGame",
                    ],
                },
            },
        },
        "required": ["activities"],
    }


async def extract_search_topic(text: str) -> str:
    """Use Gemini to distill a spoken mood/query into a short search topic for YouTube/books/music."""
    fallback = _fallback_search_topic(text)
    if settings.llm_provider.lower() != "gemini" or not settings.llm_api_key:
        return fallback
    prompt = (
        "Extract the single most relevant wellbeing/content search topic from the user's message. "
        "Return JSON only: {\"topic\":\"...\"}. "
        "The topic must be 1-5 words, suitable for searching YouTube videos, music, or books. "
        "Focus on the mood, need, or subject (e.g. anxiety relief, sleep meditation, focus music, self confidence). "
        "No diagnosis, no clinical terms, no punctuation beyond spaces.\n"
        f"User message: {text[:500]}"
    )
    try:
        async with httpx.AsyncClient(timeout=settings.llm_timeout) as client:
            response = await client.post(
                f"https://generativelanguage.googleapis.com/v1beta/models/{quote(settings.llm_model, safe='')}:generateContent",
                headers={"x-goog-api-key": settings.llm_api_key},
                json={
                    "contents": [{"parts": [{"text": prompt}]}],
                    "generationConfig": {
                        "temperature": 0.2,
                        "maxOutputTokens": 60,
                        "responseMimeType": "application/json",
                        "responseSchema": {
                            "type": "OBJECT",
                            "properties": {"topic": {"type": "STRING"}},
                            "required": ["topic"],
                        },
                    },
                },
            )
            response.raise_for_status()
        payload = response.json()
        raw = payload["candidates"][0]["content"]["parts"][0]["text"]
        topic = json.loads(raw).get("topic", "")
        topic = _clean_text(topic, 80)
        topic = re.sub(r"[^A-Za-z0-9\s'-]", " ", topic)
        topic = " ".join(topic.split())[:80].strip()
        return topic or fallback
    except (httpx.HTTPError, ProviderResponseError, KeyError, IndexError, TypeError, json.JSONDecodeError, ValueError) as exc:
        logger.warning("Gemini topic extraction failed (%s); using original query", type(exc).__name__)
        return fallback


def _fallback_search_topic(text: str) -> str:
    topic = _clean_text(text, 500)
    topic = re.sub(r"\b[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}\b", " ", topic)
    topic = re.sub(r"(?<!\w)\+?\d[\d\s().-]{6,}\d(?!\w)", " ", topic)
    topic = re.sub(r"[^\w\s'-]", " ", topic)
    return _clean_text(topic, 80) or "wellbeing"


async def _activities(
    client: httpx.AsyncClient,
    context: dict,
    query: str | None = None,
) -> list[dict]:
    if settings.llm_provider.lower() != "gemini" or not settings.llm_api_key:
        return _fallback_activities(context, query)
    language = _LANGUAGES[context["preferences"]["languages"][0]]
    signals = {
        "goals": context["goals"],
        "preferences": {
            "contentTypes": context["preferences"]["contentTypes"],
            "languages": context["preferences"]["languages"],
        },
        "mood": {
            key: context["mood"][key]
            for key in ("mood", "energy", "stress", "tags")
            if context["mood"] and key in context["mood"]
        },
        "query": query or "",
        "healthMetrics": context.get("healthMetrics"),
    }
    prompt = (
        "Create exactly three practical, gentle, non-clinical wellbeing activities for a student, "
        "including at least one mental-wellness activity and one accessible physical-wellness "
        "activity. Use wellnessFocus='mental' or 'physical' appropriately. Do not diagnose, "
        "prescribe, make medical claims, or recommend compensatory exercise. Each activity must "
        "have 2-4 simple steps and a 1-20 minute duration. Use only these non-identifying signals; "
        "do not infer identity. When health metrics are supplied, use them to tailor at least one "
        "activity as gentle context, not as a diagnosis; never invent or alter metric values. "
        "The app displays the exact summary alongside the activity. Return JSON matching the schema.\n"
        f"Requested language: {language}\n"
        f"Personalization signals: {json.dumps(signals, ensure_ascii=False)}"
    )
    response = await _post_gemini(
        client,
        f"https://generativelanguage.googleapis.com/v1beta/models/{quote(settings.llm_model, safe='')}:generateContent",
        {
            "contents": [{"parts": [{"text": prompt}]}],
            "generationConfig": {
                "temperature": 0.6,
                "maxOutputTokens": max(settings.llm_max_output_tokens, 800),
                "responseMimeType": "application/json",
                "responseSchema": _activity_schema(),
            },
        },
    )
    payload = response.json()
    try:
        text = payload["candidates"][0]["content"]["parts"][0]["text"]
        activities = json.loads(text)["activities"]
    except (KeyError, IndexError, TypeError, json.JSONDecodeError) as exc:
        raise ProviderResponseError("Invalid Gemini response") from exc
    if not isinstance(activities, list):
        raise ProviderResponseError("Invalid Gemini activities")
    result = []
    for item in activities[:3]:
        if not isinstance(item, dict):
            continue
        title = _clean_text(item.get("title"), 100)
        description = _clean_text(item.get("description"), 320)
        wellness_focus = item.get("wellnessFocus")
        raw_steps = item.get("steps")
        if wellness_focus not in {"mental", "physical"} or not isinstance(
            raw_steps, list
        ):
            continue
        steps = [_clean_text(step, 160) for step in raw_steps if isinstance(step, str)][
            :4
        ]
        try:
            duration = int(item.get("durationMinutes"))
        except (TypeError, ValueError):
            continue
        if not title or not description or not steps or not 1 <= duration <= 20:
            continue
        game = item.get("appGame")
        activity = {
            "id": f"activity-{len(result) + 1}",
            "title": title,
            "description": description,
            "wellnessFocus": wellness_focus,
            "durationMinutes": duration,
            "steps": steps,
            "appGame": game
            if isinstance(game, str) and game in _ALLOWED_GAMES
            else None,
        }
        if context.get("healthMetrics"):
            activity["healthMetrics"] = context["healthMetrics"]
        result.append(activity)
    return result


class _MissingConfiguration(Exception):
    pass


async def _configured_provider(name: str, call, setting: str) -> dict:
    try:
        items = await call()
        return _state(
            "ready" if items else "empty",
            "" if items else "No matching recommendations were found.",
            items,
        )
    except _MissingConfiguration:
        return _state(
            "not_configured", f"Configure {setting} in the backend environment."
        )
    except httpx.HTTPStatusError as exc:
        status = exc.response.status_code
        logger.warning("Recommendation provider %s returned HTTP %s", name, status)
        if status in {400, 401, 403, 404}:
            return _state(
                "configuration_error",
                "Check the provider API key, enabled API, and model configuration.",
            )
        if status == 429:
            return _state(
                "quota_limited",
                "The provider quota or rate limit was reached. Try again later.",
            )
    except httpx.HTTPError as exc:
        logger.warning(
            "Recommendation provider %s failed (%s)", name, type(exc).__name__
        )
    except (ProviderResponseError, ValueError, KeyError, TypeError) as exc:
        logger.warning(
            "Recommendation provider %s returned invalid data (%s)",
            name,
            type(exc).__name__,
        )
    return _state(
        "unavailable", "This provider is temporarily unavailable. Try again later."
    )


async def _activity_provider(client: httpx.AsyncClient, context: dict, query: str | None = None) -> dict:
    try:
        items = await _activities(client, context, query)
        if items:
            return _state("ready", "", items)
    except _MissingConfiguration:
        pass
    except (httpx.HTTPError, ProviderResponseError, ValueError, KeyError, TypeError) as exc:
        logger.warning("Recommendation provider activities failed (%s); using fallback", type(exc).__name__)
    items = _fallback_activities(context, query)
    return _state("ready" if items else "empty", "", items)


async def build_recommendations(
    db,
    uid: str,
    query: str | None = None,
    health_metrics: dict | None = None,
) -> dict:
    mood_query = qry(db, "mood_logs", ("studentId", "==", uid)).select(
        ["date", "mood", "energy", "stress", "tags", "loggedAt"]
    )
    profile, mood_rows = await asyncio.gather(
        getd(db, "student_profiles", uid),
        listd(mood_query),
    )
    profile = profile or {}
    context = _personalization(profile, mood_rows, health_metrics)
    activity_llm_configured = (
        settings.llm_provider.lower() == "gemini" and bool(settings.llm_api_key)
    )
    timeout = max(
        settings.recommendation_timeout,
        settings.llm_timeout if activity_llm_configured else 0,
    )
    q = (query or "").strip()[:120] or None
    if q:
        async with httpx.AsyncClient(timeout=timeout) as client:
            youtube, spotify, books, activities = await asyncio.gather(
                _configured_provider("youtube", lambda: _youtube(client, context, q), "YOUTUBE_API_KEY"),
                _configured_provider("spotify", lambda: _spotify(client, context, q), "SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET"),
                _configured_provider("books", lambda: _books(client, context, q), "GOOGLE_BOOKS_API_KEY"),
                _activity_provider(client, context, q),
            )
        return {
            "personalization": context,
            "query": q,
            "youtube": youtube,
            "spotify": spotify,
            "books": books,
            "activities": activities,
        }

    async with httpx.AsyncClient(timeout=timeout) as client:
        youtube, spotify, books, activities = await asyncio.gather(
            _configured_provider("youtube", lambda: _youtube(client, context), "YOUTUBE_API_KEY"),
            _configured_provider(
                "spotify",
                lambda: _spotify(client, context),
                "SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET",
            ),
            _configured_provider("books", lambda: _books(client, context), "GOOGLE_BOOKS_API_KEY"),
            _activity_provider(client, context),
        )
    return {
        "personalization": context,
        "youtube": youtube,
        "spotify": spotify,
        "books": books,
        "activities": activities,
    }
