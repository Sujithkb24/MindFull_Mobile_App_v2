# MindFull

MindFull is a student wellbeing mobile app with a Flutter frontend and Python backend. It helps users track mood, complete wellbeing assessments, chat with an assistant, view recommendations, and connect with counsellors and parents.

## Project structure

- `app1/` - Flutter mobile app
- `backend/core-api/` - FastAPI core API
- `backend/rag-service/` - Retrieval-augmented chat service
- `backend/firebase/` - Firebase configuration, rules, and indexes
- `backend/seed/` - Sample configuration and knowledge-base content

## Requirements

- Flutter 3.27 or newer
- Python 3.10 or newer
- Firebase project
- Android Studio or a connected Android device

## Quick start

### Frontend

```bash
cd app1
flutter pub get
flutter run
```

Add Firebase configuration for Android as `app1/android/app/google-services.json`. See [FIREBASE_CONFIG_GUIDE.md](FIREBASE_CONFIG_GUIDE.md) for setup details.

### Backend

```bash
cd backend/core-api
python -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

In a second terminal:

```bash
cd backend/rag-service
python -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
uvicorn app.main:app --port 8001
```

The API documentation is available at `http://localhost:8000/docs`. Additional setup and environment variable instructions are in [backend/README.md](backend/README.md).
