# MindFull Backend Setup Guide

Complete step-by-step guide to set up Firebase and the backend services.

## Prerequisites

✅ You have installed:
- Python 3.14.0
- Node.js v24.22.0
- npm 11.19.1
- Firebase CLI 15.15.0

---

## Part 1: Firebase Cloud Setup (Production)

### Step 1.1: Create Firebase Project

1. Go to [Firebase Console](https://console.firebase.google.com/)
2. Click **"Add project"**
3. Enter project name: `mindfull-app` (or your preferred name)
4. Disable Google Analytics (optional for now)
5. Click **"Create Project"** and wait for setup to complete

### Step 1.2: Enable Authentication

1. In Firebase Console, go to **Authentication** → **Get Started**
2. Click on **Email/Password** provider
3. Enable **Email/Password** authentication
4. Click **Save**

### Step 1.3: Enable Firestore Database

1. Go to **Firestore Database** → **Create database**
2. Select **Start in test mode** (we'll deploy proper rules later)
3. Choose your preferred location (e.g., `us-central1` or closest to you)
4. Click **Enable**

### Step 1.4: Enable Cloud Storage

1. Go to **Storage** → **Get started**
2. Select **Start in test mode**
3. Choose the same location as Firestore
4. Click **Done**

### Step 1.5: Get Firebase Configuration

1. Go to **Project Settings** (gear icon ⚙️) → **General** tab
2. Scroll to **"Your apps"** section
3. Click the **Web icon** (`</>`)
4. Register app:
   - App nickname: `mindfull-web`
   - Don't check "Firebase Hosting"
   - Click **Register app**
5. **Copy the firebaseConfig object** - you'll need this later
6. Click **Continue to console**

### Step 1.6: Generate Service Account Key (for Backend)

1. Go to **Project Settings** → **Service accounts** tab
2. Click **"Generate new private key"**
3. Click **"Generate key"** (downloads a JSON file)
4. **Save this file securely** - you'll need it for production deployment
5. **Never commit this file to git!**

---

## Part 2: Local Development Setup

### Step 2.1: Set Up Core API Service

Open a terminal and navigate to the backend directory:

```bash
cd "D:\Mindfull Mobile App\backend\core-api"
```

#### Create Python Virtual Environment

```bash
# Create virtual environment
python -m venv venv

# Activate it (Windows)
.\venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt
```

#### Configure Environment Variables

```bash
# Copy example env file
cp .env.example .env
```

The `.env` file is already configured for local development with these defaults:
```
APP_ENV=local
FIREBASE_PROJECT_ID=mindfull-local
FIRESTORE_EMULATOR_HOST=localhost:8080
FIREBASE_AUTH_EMULATOR_HOST=localhost:9099
RAG_SERVICE_URL=http://localhost:8001
RAG_TOKEN=dev-rag-token
INTERNAL_TOKEN=dev-internal-token
ALLOWED_ORIGINS=http://localhost:5173
TURN_SECRET=dev-turn-secret
TURN_HOST=localhost
DATA_DIR=../data
SEED_DIR=../seed
ENABLE_SCHEDULER=true
```

**No changes needed for local development!**

### Step 2.2: Set Up RAG Service

Open a **new terminal** window:

```bash
cd "D:\Mindfull Mobile App\backend\rag-service"
```

#### Create Python Virtual Environment

```bash
# Create virtual environment
python -m venv venv

# Activate it (Windows)
.\venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt
```

#### Configure Environment Variables

```bash
# Copy example env file
cp .env.example .env
```

Check what's in the `.env.example` to see what needs configuration.

### Step 2.3: Start Firebase Emulators

Open a **new terminal** window (Terminal 1):

```bash
cd "D:\Mindfull Mobile App\backend\firebase"

# Start the emulators
firebase emulators:start --only auth,firestore,storage
```

You should see output like:
```
┌─────────────────────────────────────────────────────────────┐
│ ✔  All emulators ready!                                      │
├─────────────────────────────────────────────────────────────┤
│ ┌───────────┬────────────────┬─────────────────────────────┐│
│ │ Emulator  │ Host:Port      │ View in Emulator Suite      ││
│ ├───────────┼────────────────┼─────────────────────────────┤│
│ │ Auth      │ localhost:9099 │ http://localhost:4000/auth  ││
│ │ Firestore │ localhost:8080 │ http://localhost:4000/fire… ││
│ │ Storage   │ localhost:9199 │ http://localhost:4000/stor… ││
│ └───────────┴────────────────┴─────────────────────────────┘│
│ Emulator Hub running at localhost:4400                       │
│ Other reserved ports: 4500, 9150                             │
└─────────────────────────────────────────────────────────────┘
```

**Keep this terminal running!**

Access the Emulator UI at: http://localhost:4000

### Step 2.4: Seed the Database

Open your **core-api terminal** (Terminal 2) and ensure the virtual environment is activated:

```bash
cd "D:\Mindfull Mobile App\backend\core-api"
.\venv\Scripts\activate

# Set environment variables (Windows)
set FIRESTORE_EMULATOR_HOST=localhost:8080
set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099

# Seed all initial data
python manage.py seed all
```

This will populate:
- Mental health assessment instruments (PHQ-9, GAD-7, PHQ-A, Sleep Study)
- Achievement definitions
- App configuration (helplines, settings)
- Resource library
- Gamification rules

### Step 2.5: Create a Test Counsellor Account

Still in the core-api terminal:

```bash
python manage.py counsellor create counsellor@mindfull.com "Dr. Test Counsellor" --password Test1234! --on-duty
```

Save these credentials:
- Email: `counsellor@mindfull.com`
- Password: `Test1234!`

### Step 2.6: Start Core API Service

In the **core-api terminal** (Terminal 2):

```bash
# Make sure environment variables are set
set FIRESTORE_EMULATOR_HOST=localhost:8080
set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099

# Start the API server
uvicorn app.main:app --reload --port 8000
```

The API will be available at: http://localhost:8000

API Documentation: http://localhost:8000/docs

**Keep this terminal running!**

### Step 2.7: Start RAG Service

Open your **rag-service terminal** (Terminal 3) and ensure the virtual environment is activated:

```bash
cd "D:\Mindfull Mobile App\backend\rag-service"
.\venv\Scripts\activate

# Start the RAG service
uvicorn app.main:app --port 8001
```

The RAG service will be available at: http://localhost:8001

**Keep this terminal running!**

### Step 2.8: Set Up Knowledge Base (Optional)

If you want to set up the RAG knowledge base with demo content:

In the **core-api terminal**:

```bash
# Add knowledge base cards (if you have them in seed/kb/)
# python manage.py kb add ../seed/kb/sleep.md
# python manage.py kb add ../seed/kb/anxiety.md
# etc...

# Ingest and build index
# python manage.py kb ingest <docId>
# python manage.py kb build-index
# python manage.py kb activate v0001

# Test a query
# python manage.py kb test-query "how to sleep better"
```

**Or** use the local RAG service without Firestore:

```bash
cd "D:\Mindfull Mobile App\backend\rag-service"
set USE_FIRESTORE=false
python -m app.build_local ../seed/kb
```

---

## Part 3: Verify Everything is Running

You should now have **3 terminals running**:

1. **Terminal 1**: Firebase Emulators (port 4000, 8080, 9099, 9199)
2. **Terminal 2**: Core API (port 8000)
3. **Terminal 3**: RAG Service (port 8001)

### Quick Health Check

Open your browser or use curl:

```bash
# Check Core API
curl http://localhost:8000/health

# Check RAG Service
curl http://localhost:8001/health

# Check Firestore Emulator
curl http://localhost:8080

# View Emulator UI
# Open: http://localhost:4000
```

### Test the API

Go to: http://localhost:8000/docs

You'll see the interactive API documentation (Swagger UI). Try:
1. **POST /api/v1/register** - Register a new user
2. **POST /api/v1/login** - Login with the user
3. Use the token to test other endpoints

---

## Part 4: Testing

### Run Core API Tests

```bash
cd "D:\Mindfull Mobile App\backend\core-api"
.\venv\Scripts\activate
set ENABLE_SCHEDULER=false
pytest
```

### Run RAG Service Tests

```bash
cd "D:\Mindfull Mobile App\backend\rag-service"
.\venv\Scripts\activate
set EMBED_MODEL=hash
pytest
```

---

## Part 5: Deploy Firebase Rules & Indexes (Production)

When you're ready to deploy to production:

### Login to Firebase

```bash
firebase login
```

### Select Your Project

```bash
firebase use --add
# Select your project from the list
# Give it an alias like "production"
```

### Deploy Firestore Rules & Indexes

```bash
cd "D:\Mindfull Mobile App\backend\firebase"

# Deploy rules and indexes
firebase deploy --only firestore:rules
firebase deploy --only firestore:indexes

# Deploy storage rules
firebase deploy --only storage
```

---

## Common Issues & Solutions

### Issue: Firebase emulators won't start

**Solution**: Check if ports are already in use:
```bash
netstat -ano | findstr :8080
netstat -ano | findstr :9099
netstat -ano | findstr :4000
```

Kill processes using these ports or change ports in `firebase/firebase.json`.

### Issue: Python module not found

**Solution**: Make sure virtual environment is activated:
```bash
.\venv\Scripts\activate
pip install -r requirements.txt
```

### Issue: Can't connect to emulators

**Solution**: Ensure environment variables are set:
```bash
set FIRESTORE_EMULATOR_HOST=localhost:8080
set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099
```

### Issue: Seed command fails

**Solution**: Make sure Firebase emulators are running first (Terminal 1), then run seed in Terminal 2.

---

## Environment Variables Reference

### Core API (.env)

| Variable | Local Value | Production Value |
|----------|-------------|------------------|
| `APP_ENV` | `local` | `production` |
| `FIREBASE_PROJECT_ID` | `mindfull-local` | Your Firebase project ID |
| `FIRESTORE_EMULATOR_HOST` | `localhost:8080` | (remove for production) |
| `FIREBASE_AUTH_EMULATOR_HOST` | `localhost:9099` | (remove for production) |
| `RAG_SERVICE_URL` | `http://localhost:8001` | Your RAG service URL |
| `RAG_TOKEN` | `dev-rag-token` | Strong random token |
| `INTERNAL_TOKEN` | `dev-internal-token` | Strong random token |
| `ALLOWED_ORIGINS` | `http://localhost:5173` | Your frontend URLs |

### RAG Service (.env)

Check `backend/rag-service/.env.example` for required variables.

---

## Next Steps

1. ✅ Set up frontend mobile app to connect to `http://localhost:8000`
2. ✅ Test user registration and login
3. ✅ Test assessment instruments
4. ✅ Test counsellor features
5. ✅ Deploy to production when ready

---

## Useful Commands

### Management Commands

```bash
cd backend/core-api

# Seed operations
python manage.py seed all
python manage.py seed instruments
python manage.py seed achievements
python manage.py seed config
python manage.py seed resources
python manage.py seed rules

# Counsellor management
python manage.py counsellor create <email> <name> --password <pass>
python manage.py counsellor list
python manage.py counsellor set-duty <email> --on/--off

# Knowledge base
python manage.py kb add <file>
python manage.py kb list
python manage.py kb ingest <docId>
python manage.py kb build-index
python manage.py kb activate <version>
python manage.py kb test-query "<query>"
python manage.py kb eval
```

### Docker Compose (Alternative)

If you prefer Docker:

```bash
cd backend
docker-compose up
```

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│                        Mobile App                            │
│                   (React Native/Expo)                        │
└────────────────────┬────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────────────────────┐
│                    Core API (FastAPI)                        │
│                   http://localhost:8000                      │
│  • Auth & User Management                                    │
│  • Assessment Scoring                                        │
│  • Counsellor Management                                     │
│  • Gamification & Achievements                               │
│  • Crisis Detection & Escalation                             │
│  • WebRTC Signaling                                          │
└────────┬────────────────────────────┬───────────────────────┘
         │                            │
         ▼                            ▼
┌─────────────────────┐    ┌─────────────────────┐
│   RAG Service       │    │  Firebase Services  │
│  (Multilingual      │    │  • Authentication   │
│   Knowledge Base)   │    │  • Firestore DB     │
│ http://localhost:   │    │  • Cloud Storage    │
│       8001          │    │  Emulator:          │
│                     │    │  http://localhost:  │
│                     │    │       4000          │
└─────────────────────┘    └─────────────────────┘
```

---

## Support

- Check `backend/README.md` for implementation details
- API Documentation: http://localhost:8000/docs (when running)
- Firebase Emulator UI: http://localhost:4000 (when running)

---

**Last Updated**: 2026-11-03
