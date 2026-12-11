import asyncio
import json
from datetime import timedelta

import httpx
import pytest

from app.core.utils import tz_today
from app.schemas import RecRefresh
from app.services.recommender import external


def test_recommendation_health_metrics_validate_camel_case_and_ranges():
    request = RecRefresh.model_validate(
        {
            "query": "gentle walk",
            "healthMetrics": {
                "periodDays": 7,
                "daysWithData": 5,
                "avgSteps": 4200,
                "avgActiveCalories": 185.5,
            },
        }
    )

    assert request.query == "gentle walk"
    assert request.health_metrics.avg_steps == 4200
    with pytest.raises(ValueError):
        RecRefresh.model_validate(
            {
                "healthMetrics": {
                    "periodDays": 30,
                    "daysWithData": 5,
                    "avgSteps": 4200,
                }
            }
        )


def test_personalization_uses_recent_non_sensitive_signals_only():
    today = tz_today().isoformat()
    old_date = (tz_today() - timedelta(days=30)).isoformat()
    context = external._personalization(
        {
            "goals": ["reduce_stress", "focus", "unexpected"],
            "preferences": {
                "contentTypes": ["video", "audio", "private"],
                "languages": ["hi", "xx"],
            },
            "course": "Private course name",
        },
        [
            {
                "date": old_date,
                "mood": 5,
                "note": "old note must not be used",
                "tags": ["sleep"],
            },
            {
                "date": today,
                "mood": 2,
                "energy": 3,
                "stress": 4,
                "tags": ["sleep", "private-tag"],
                "note": "private note must not be used",
            },
        ],
    )

    assert context == {
        "goals": ["reduce_stress", "focus"],
        "preferences": {"contentTypes": ["video", "audio"], "languages": ["hi"]},
        "mood": {
            "date": today,
            "mood": 2,
            "energy": 3,
            "stress": 4,
            "tags": ["sleep"],
        },
    }
    assert "note" not in str(context)
    assert "course" not in str(context)


@pytest.mark.asyncio
async def test_provider_setup_is_reported_without_hiding_empty_configuration():
    async def missing():
        raise external._MissingConfiguration("YOUTUBE_API_KEY")

    result = await external._configured_provider("youtube", missing, "YOUTUBE_API_KEY")

    assert result == {
        "status": "not_configured",
        "message": "Configure YOUTUBE_API_KEY in the backend environment.",
        "items": [],
    }


@pytest.mark.asyncio
async def test_recommendations_are_personalized_and_do_not_send_notes(monkeypatch):
    today = tz_today().isoformat()
    profile = {
        "goals": ["sleep_better"],
        "preferences": {"contentTypes": ["book", "exercise"], "languages": ["kn"]},
    }
    mood_rows = [
        {
            "date": today,
            "mood": 2,
            "stress": 4,
            "tags": ["sleep"],
            "note": "never pass this private note to a provider",
        }
    ]
    captured = {}

    async def getd(db, collection, document):
        assert collection == "student_profiles" and document == "student-1"
        return profile

    async def listd(query):
        return mood_rows

    def qry(db, collection, *conditions):
        assert collection == "mood_logs"
        assert conditions == (("studentId", "==", "student-1"),)

        class MoodQuery:
            def select(self, fields):
                assert fields == [
                    "date",
                    "mood",
                    "energy",
                    "stress",
                    "tags",
                    "loggedAt",
                ]
                return self

        return MoodQuery()

    async def provider(name, client, context):
        captured[name] = context
        return [{"id": name}]

    monkeypatch.setattr(external, "getd", getd)
    monkeypatch.setattr(external, "listd", listd)
    monkeypatch.setattr(external, "qry", qry)
    for name in ("youtube", "spotify", "books", "activities"):

        async def fake(client, context, query=None, provider_name=name):
            return await provider(provider_name, client, context)

        function_name = "_activities" if name == "activities" else f"_{name}"
        monkeypatch.setattr(external, function_name, fake)

    health_metrics = {
        "periodDays": 7,
        "daysWithData": 5,
        "avgSteps": 4200,
        "avgActiveCalories": 185.5,
    }
    result = await external.build_recommendations(
        object(), "student-1", "gentle walk", health_metrics
    )

    assert all(
        result[key]["items"] == [{"id": key}]
        for key in ("youtube", "spotify", "books", "activities")
    )
    assert all(
        value["preferences"]["languages"] == ["kn"] for value in captured.values()
    )
    assert all(value["mood"]["stress"] == 4 for value in captured.values())
    assert all(value["healthMetrics"] == health_metrics for value in captured.values())
    assert result["query"] == "gentle walk"
    assert all("note" not in str(value) for value in captured.values())


@pytest.mark.asyncio
async def test_catalog_providers_return_validated_external_links(monkeypatch):
    monkeypatch.setattr(external.settings, "youtube_api_key", "test-youtube")
    monkeypatch.setattr(external.settings, "spotify_client_id", "test-client")
    monkeypatch.setattr(external.settings, "spotify_client_secret", "test-secret")
    monkeypatch.setattr(external.settings, "google_books_api_key", "test-books")
    monkeypatch.setattr(external, "_SPOTIFY_TOKEN", "")
    monkeypatch.setattr(external, "_SPOTIFY_TOKEN_EXPIRES", 0.0)
    track_id = "0123456789012345678901"

    def respond(request):
        if request.url.path.endswith("/youtube/v3/search"):
            assert request.url.params["relevanceLanguage"] == "kn"
            assert "test-youtube" not in str(request.url)
            assert request.headers["x-goog-api-key"] == "test-youtube"
            return httpx.Response(
                200,
                json={
                    "items": [
                        {
                            "id": {"videoId": "abcdefghijk"},
                            "snippet": {
                                "title": "Guided breathing",
                                "thumbnails": {
                                    "high": {
                                        "url": "https://img.youtube.test/video.jpg"
                                    }
                                },
                            },
                        }
                    ]
                },
            )
        if request.url.path.endswith("/api/token"):
            return httpx.Response(
                200, json={"access_token": "test-token", "expires_in": 3600}
            )
        if request.url.path.endswith("/v1/search"):
            return httpx.Response(
                200,
                json={
                    "tracks": {
                        "items": [
                            {
                                "id": track_id,
                                "name": "Calm track",
                                "artists": [{"name": "Artist"}],
                                "album": {"name": "Album", "images": []},
                            }
                        ]
                    }
                },
            )
        if request.url.path.endswith("/v1/volumes"):
            assert "test-books" not in str(request.url)
            assert request.headers["x-goog-api-key"] == "test-books"
            return httpx.Response(
                200,
                json={
                    "items": [
                        {
                            "id": "volume-1",
                            "volumeInfo": {
                                "title": "Mindful habits",
                                "authors": ["Author"],
                            },
                        }
                    ]
                },
            )
        raise AssertionError(
            f"Unexpected provider request: {request.url.host}{request.url.path}"
        )

    context = {
        "goals": ["reduce_stress"],
        "preferences": {"languages": ["kn"]},
        "mood": {"mood": 2, "stress": 4, "tags": ["sleep"]},
    }
    async with httpx.AsyncClient(transport=httpx.MockTransport(respond)) as client:
        youtube, spotify, books = await asyncio.gather(
            external._youtube(client, context),
            external._spotify(client, context),
            external._books(client, context),
        )

    assert youtube[0]["url"] == "https://www.youtube.com/watch?v=abcdefghijk"
    assert spotify[0]["url"] == f"https://open.spotify.com/track/{track_id}"
    assert books[0]["url"] == "https://books.google.com/books?id=volume-1"
    assert "test-youtube" not in str(youtube)
    assert "test-secret" not in str(spotify)
    assert "test-books" not in str(books)


@pytest.mark.asyncio
async def test_gemini_activity_generation_omits_notes_and_limits_app_actions(
    monkeypatch,
):
    monkeypatch.setattr(external.settings, "llm_provider", "gemini")
    monkeypatch.setattr(external.settings, "llm_api_key", "test-gemini")
    captured = {}

    def respond(request):
        captured["body"] = json.loads(request.content)
        captured["url"] = str(request.url)
        captured["api_key"] = request.headers.get("x-goog-api-key")
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "content": {
                            "parts": [
                                {
                                    "text": json.dumps(
                                        {
                                            "activities": [
                                                {
                                                    "title": "Slow breathing",
                                                    "description": "Take a quiet pause.",
                                                    "wellnessFocus": "mental",
                                                    "durationMinutes": 5,
                                                    "steps": [
                                                        "Sit comfortably",
                                                        "Breathe slowly",
                                                    ],
                                                    "appGame": "steady_breath",
                                                },
                                                {
                                                    "title": "Untrusted action",
                                                    "description": "A general idea.",
                                                    "wellnessFocus": "physical",
                                                    "durationMinutes": 8,
                                                    "steps": ["Take a short walk"],
                                                    "appGame": "open_any_url",
                                                },
                                                {
                                                    "title": "Too long",
                                                    "description": "Outside the allowed duration.",
                                                    "wellnessFocus": "physical",
                                                    "durationMinutes": 90,
                                                    "steps": ["Do something"],
                                                    "appGame": "none",
                                                },
                                            ]
                                        }
                                    )
                                }
                            ]
                        }
                    }
                ]
            },
        )

    async with httpx.AsyncClient(transport=httpx.MockTransport(respond)) as client:
        activities = await external._activities(
            client,
            {
                "goals": ["mindfulness"],
                "preferences": {"contentTypes": ["exercise"], "languages": ["en"]},
                "mood": {
                    "mood": 2,
                    "stress": 4,
                    "tags": ["sleep"],
                    "note": "this private note must never reach Gemini",
                },
                "healthMetrics": {
                    "periodDays": 7,
                    "daysWithData": 5,
                    "avgSteps": 4200,
                    "avgActiveCalories": 185.5,
                },
            },
            "gentle walk",
        )

    prompt = captured["body"]["contents"][0]["parts"][0]["text"]
    assert "private note" not in prompt
    assert "mindfulness" in prompt
    assert "4200" in prompt
    assert "185.5" in prompt
    assert "gentle walk" in prompt
    assert "test-gemini" not in captured["url"]
    assert captured["api_key"] == "test-gemini"
    assert len(activities) == 2
    assert {activity["wellnessFocus"] for activity in activities} == {
        "mental",
        "physical",
    }
    assert activities[0]["healthMetrics"]["avgSteps"] == 4200
    assert activities[0]["appGame"] == "steady_breath"
    assert activities[1]["appGame"] is None


@pytest.mark.asyncio
async def test_gemini_retries_transient_server_errors(monkeypatch):
    calls = 0

    def respond(request):
        nonlocal calls
        calls += 1
        if calls == 1:
            return httpx.Response(503, request=request)
        return httpx.Response(200, json={"ok": True}, request=request)

    monkeypatch.setattr(external, "_GEMINI_RETRY_DELAYS", (0, 0))
    async with httpx.AsyncClient(transport=httpx.MockTransport(respond)) as client:
        response = await external._post_gemini(
            client,
            "https://generativelanguage.googleapis.com/v1beta/test",
            {"contents": []},
        )

    assert response.json() == {"ok": True}
    assert calls == 2


@pytest.mark.asyncio
@pytest.mark.parametrize("status_code", [429, 503])
async def test_voice_search_falls_back_to_redacted_query_on_gemini_error(
    monkeypatch, status_code
):
    monkeypatch.setattr(external.settings, "llm_provider", "gemini")
    monkeypatch.setattr(external.settings, "llm_api_key", "test-gemini")

    async def unavailable(*args, **kwargs):
        request = httpx.Request(
            "POST", "https://generativelanguage.googleapis.com/v1beta/test"
        )
        response = httpx.Response(status_code, request=request)
        raise httpx.HTTPStatusError(
            "Gemini unavailable", request=request, response=response
        )

    monkeypatch.setattr(external, "_post_gemini", unavailable)
    topic = await external.extract_search_topic(
        "Find relaxing music for sleep; email student@example.com, phone 9876543210"
    )

    assert "relaxing music for sleep" in topic
    assert "student@example.com" not in topic
    assert "9876543210" not in topic
