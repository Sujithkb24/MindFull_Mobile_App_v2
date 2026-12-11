# MindFull backend (Firebase + FastAPI + RAG)

Implements Backend Implementation Document v1.1: `core-api` (FastAPI, Firestore, role/consent/alias guards, scoring, recommender, crisis workflow, auto-assignment, guardians, counselling, WebRTC signalling support), `rag-service` (extractive multilingual RAG), `manage.py` (operator CLI, no admin API), `firebase/` (rules, indexes, emulator config), `seed/` (instruments, rules, resources, achievements, config, demo KB cards).

## Run locally with your Firebase project (no emulators)

The backend uses Firebase Admin SDK and Google Cloud Firestore with Application Default Credentials (ADC). No Firebase web-app config is needed by these Python services. In Firebase Console, enable Authentication (Email/Password if used by your client) and create a Firestore database. Make sure the identity used below has permission to access Firebase Authentication and Firestore.

Authenticate on your development machine using either:

- **Recommended:** install the Google Cloud CLI and run `gcloud auth application-default login`.
- **Service account:** set `GOOGLE_APPLICATION_CREDENTIALS` to the path of a service-account JSON file stored outside this repository. Never commit or paste the key into an `.env` file.

Use the Firebase **Project ID** (not the display name) in both service env files. Create `backend\core-api\.env` from `.env.example`, then remove the `FIRESTORE_EMULATOR_HOST` and `FIREBASE_AUTH_EMULATOR_HOST` lines and set at least:

```env
APP_ENV=local
FIREBASE_PROJECT_ID=your-firebase-project-id
RAG_SERVICE_URL=http://localhost:8001
RAG_TOKEN=use-the-same-random-value-in-both-services
INTERNAL_TOKEN=replace-with-a-private-random-value
ALLOWED_ORIGINS=http://localhost:5173
ENABLE_SCHEDULER=true
```

Create `backend\rag-service\.env` from its `.env.example`; remove its `FIRESTORE_EMULATOR_HOST` line and set:

```env
FIREBASE_PROJECT_ID=your-firebase-project-id
USE_FIRESTORE=true
RAG_TOKEN=use-the-same-random-value-in-both-services
```

Do not set either emulator host in your shell or `.env` files. In PowerShell, clear any emulator variables in the current terminal before starting the services:

```powershell
Remove-Item Env:FIRESTORE_EMULATOR_HOST -ErrorAction SilentlyContinue
Remove-Item Env:FIREBASE_AUTH_EMULATOR_HOST -ErrorAction SilentlyContinue
```

Install dependencies and run each service in its own PowerShell terminal:

```powershell
# Terminal 1: Core API
cd "D:\Mindfull Mobile App\backend\core-api"
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

```powershell
# Terminal 2: RAG service
cd "D:\Mindfull Mobile App\backend\rag-service"
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn app.main:app --port 8001
```

The Core API is at `http://localhost:8000/docs`; its health endpoint is `http://localhost:8000/api/v1/health`. Keep the RAG service running for chat/RAG features. The first RAG start may download the configured embedding model.

## Personalized recommendations

The app's `/api/v1/recommendations` endpoint fetches YouTube videos, Spotify tracks, Google Books volumes, and Gemini-generated mental- and physical-wellness activities. Personalization uses onboarding goals/languages and recent mood ratings/tags; private mood notes and account identifiers are not sent to providers. With the user's separate in-app opt-in, a seven-day aggregate of Health Connect activity metrics is sent to the Core API and Gemini for activity recommendations. This aggregate is not persisted by the API. The old Firestore resource/rule generator is no longer used for onboarding or the recommendations feed.

Copy the variables below into `backend\core-api\.env` (the template is `backend\core-api\.env.example`):

```env
YOUTUBE_API_KEY=...
SPOTIFY_CLIENT_ID=...
SPOTIFY_CLIENT_SECRET=...
GOOGLE_BOOKS_API_KEY=...
LLM_PROVIDER=gemini
LLM_API_KEY=...
LLM_MODEL=gemini-3.6-flash
```

Enable YouTube Data API v3 and Google Books API in a Google Cloud project, create a Spotify Developer app for its client credentials, and configure one Gemini API key as `LLM_API_KEY`. Gemini uses that same key for voice-search topic extraction and activity recommendations. No Groq key is required. Restrict each key to its required API and keep all credentials server-side; never add them to Flutter config. Restart the Core API after changing `.env`. Categories report their own setup or availability status, so one missing provider does not prevent results from the others. External services can impose quotas or return no matches.

**Important:** `python manage.py seed all` writes seed records to the configured Firestore project. Run it only when you intend to initialize/update that real database; it is not required just to start the API. The Firebase CLI/emulators are not needed for this setup.

The bundled `start-dev.bat` and `start-core-api.bat` scripts are emulator-oriented; use the commands above for your real Firebase project. `SETUP_GUIDE.md` also describes the emulator workflow.
Knowledge base: `python manage.py kb add ../seed/kb/<card>.md` (each card), `kb ingest <docId>`, `kb build-index`, `kb activate v0001`, `kb test-query "how to sleep better"`, `kb eval`.
Without Firestore: `cd rag-service && USE_FIRESTORE=false python -m app.build_local ../seed/kb` builds and activates an index from the seed cards.
Create a counsellor: `python manage.py counsellor create dr@x.edu "Dr X" --password Test1234! --on-duty`.
Tests: `cd core-api && ENABLE_SCHEDULER=false pytest` and `cd rag-service && EMBED_MODEL=hash pytest`.
`EMBED_MODEL=hash` uses a hashing embedder fallback (no model download); production uses `intfloat/multilingual-e5-small`.

## Notes and deviations
- API base `/api/v1`. Local dev returns the guardian invite code as `devCode`; codes are logged by `services/outbound.py` (plug in SMS/email there).
- Rate limiting is in-memory (single local instance). Delayed tasks (crisis escalation) are `delayed_tasks` rows polled each minute by APScheduler.
- Cross-encoder reranking, OCR for scanned PDFs, Cloud Tasks/KMS/GCS production wiring beyond the `gcp` provider stubs, and the section 15 emulator integration/load tests are not included.
- Hindi/Kannada strings, crisis phrase lists, crisis notices and instrument text (English only in seed; add translations with `instrument add`) are drafts and need clinical/bilingual review. Seed KB cards and resources are placeholders (`DEMO-UNREVIEWED`). Kannada KB content is not provided, so Kannada is not in `enabledLanguages`.
- Helplines and campus contacts in `seed/app_config.json` must be verified; legal review for minors is still required.
- The API was validated by unit tests and import checks only; it has not been exercised against the Firebase emulator.

## Agentic RAG with memory
See rag-service/RAG_PIPELINE.md. Set `LLM_PROVIDER`, `LLM_API_KEY` (and optionally `TAVILY_API_KEY`) in rag-service/.env to enable generated answers; otherwise answers stay extractive. New consent scopes: `chatMemory` (personalised chat and memory, student only) and `assessmentDetails` (was missing from the allowed scopes list, so students could not grant it). Chat memory and web search need legal and clinical review before use with minors; web search is always off for minors.
Mood and reflection from chat are stored only in the student’s private memory, not in their mood log. That keeps inferred mood out of anything counsellors can see.

## Guardrails for RAG
Safety first: crisis, out-of-scope and greeting checks run before any LLM call, so a crisis message never reaches the model.
Output guard: it rejects dosages, diagnoses and self-harm method text. A rejected or failed answer falls back to the old extractive answer.
Web search privacy: the Tavily query is built from a fixed wellness vocabulary, never your message text, and is limited to a trusted domain list. It is off by default and always off for minors.
Web content: web passages are used only if the LLM grading succeeds, and they are marked unreviewed in the sources.
Memory consent: memory runs only when the student turns on a new chatMemory consent. Turning it off deletes the memory.
Memory visibility: students can view or delete their memory at GET/DELETE /chat/memory. Counsellors and parents never see memory, inferred mood or reflections.



# Terminal 1: Core API
cd "D:\Mindfull Mobile App\backend\core-api"
python -m venv venv                  # first time
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt       # first time / deps changed
uvicorn app.main:app --reload --port 8000
# Terminal 2: RAG service
cd "D:\Mindfull Mobile App\backend\rag-service"
python -m venv venv                  # first time
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt       # first time / deps changed
uvicorn app.main:app --port 8001