# MindFull Backend Setup - Firebase Spark (Free) Plan

This guide is for setting up the backend with Firebase's **free Spark plan**, which includes:
- ✅ Firebase Authentication
- ✅ Firestore Database
- ❌ Cloud Storage (requires Blaze plan)

## Key Changes for Spark Plan

### What's Disabled
- **Cloud Storage emulator** - removed from firebase.json
- **File uploads** - any features requiring Cloud Storage won't work
- **Profile pictures, document uploads** - need alternative solutions

### Workarounds for Free Plan

#### Option 1: Use Base64 for Images (Simple)
Store small images (profile pictures) as Base64 strings in Firestore.
- ⚠️ Limited to small images (<1MB)
- Increases Firestore document size

#### Option 2: Use External Storage (Recommended)
- Use services like Cloudinary (free tier: 25GB storage)
- Use ImgBB for image hosting
- Use your own server storage

#### Option 3: Upgrade to Blaze Later
When you need storage, upgrade to Blaze plan:
- Pay-as-you-go pricing
- Free tier included (5GB storage)
- Only pay for usage beyond free tier

---

## Quick Start (Spark Plan)

### Step 1: Start Firebase Emulators (Auth + Firestore only)

Open **Terminal 1**:
```bash
cd "D:\Mindfull Mobile App\backend"
start-emulators.bat
```

You'll see:
```
┌─────────────────────────────────────────────────────────────┐
│ ✔  All emulators ready!                                      │
├─────────────────────────────────────────────────────────────┤
│ ┌───────────┬────────────────┬─────────────────────────────┐│
│ │ Emulator  │ Host:Port      │ View in Emulator Suite      ││
│ ├───────────┼────────────────┼─────────────────────────────┤│
│ │ Auth      │ localhost:9099 │ http://localhost:4000/auth  ││
│ │ Firestore │ localhost:8080 │ http://localhost:4000/fire… ││
│ └───────────┴────────────────┴─────────────────────────────┘│
└─────────────────────────────────────────────────────────────┘
```

**Note**: No Storage emulator (this is correct for Spark plan)

### Step 2: Start Core API

Open **Terminal 2**:
```bash
cd "D:\Mindfull Mobile App\backend"
start-core-api.bat
```

Wait for:
```
INFO:     Uvicorn running on http://localhost:8000
INFO:     Application startup complete.
```

### Step 3: Seed Database

Open **Terminal 3** (or wait for Core API to fully start):
```bash
cd "D:\Mindfull Mobile App\backend"
seed-database.bat
```

This creates:
- Mental health instruments (PHQ-9, GAD-7, etc.)
- Test counsellor account
- App configuration
- Resources and achievements

**Test Credentials**:
- Email: `counsellor@mindfull.com`
- Password: `Test1234!`

### Step 4: Start RAG Service

Open **Terminal 4** (or reuse Terminal 3):
```bash
cd "D:\Mindfull Mobile App\backend"
start-rag-service.bat
```

---

## Verify Everything Works

### Check Services

1. **Firebase Emulator UI**: http://localhost:4000
   - View users in Authentication
   - Browse Firestore collections
   
2. **Core API Docs**: http://localhost:8000/docs
   - Test API endpoints
   - Try user registration

3. **RAG Service**: http://localhost:8001

### Test User Registration

Go to http://localhost:8000/docs and try:

**POST /api/v1/register**
```json
{
  "email": "test@example.com",
  "password": "Test1234!",
  "name": "Test User",
  "language": "en",
  "role": "student"
}
```

---

## Firebase Cloud Setup (Spark Plan)

### Step 1: Create Firebase Project

1. Go to https://console.firebase.google.com/
2. Click **"Add project"**
3. Name: `mindfull-app`
4. **Disable** Google Analytics (optional)
5. Click **"Create Project"**

### Step 2: Check Your Plan

1. Click on **"Upgrade"** in the left sidebar
2. Confirm you're on **Spark (Free)** plan
3. Note the quotas:
   - **Firestore**: 1 GB storage, 50K reads/day, 20K writes/day
   - **Authentication**: Unlimited
   - **Cloud Storage**: ❌ Not available

### Step 3: Enable Authentication

1. Go to **Authentication** → **Get Started**
2. Enable **Email/Password**
3. Click **Save**

### Step 4: Enable Firestore

1. Go to **Firestore Database** → **Create database**
2. Select **Start in test mode**
3. Choose location (e.g., `us-central1` or nearest)
4. Click **Enable**

### Step 5: Get Firebase Config

1. Go to **Project Settings** (⚙️) → **General**
2. Scroll to **"Your apps"**
3. Click Web icon (`</>`)
4. Register app: `mindfull-web`
5. **Copy the config**:

```javascript
const firebaseConfig = {
  apiKey: "AIza...",
  authDomain: "mindfull-app.firebaseapp.com",
  projectId: "mindfull-app",
  storageBucket: "mindfull-app.appspot.com",
  messagingSenderId: "123456789",
  appId: "1:123456789:web:abcdef"
};
```

**Save this** - you'll need it for your mobile app!

### Step 6: Deploy Firestore Rules

```bash
cd "D:\Mindfull Mobile App\backend"

# Login to Firebase
firebase login

# Add your project
firebase use --add
# Select your project from the list
# Give it alias: "production"

# Deploy Firestore rules and indexes
firebase deploy --only firestore
```

---

## Production Environment Variables

When deploying to production, update `backend/core-api/.env`:

```env
APP_ENV=production
FIREBASE_PROJECT_ID=mindfull-app  # Your actual project ID
# Remove emulator hosts:
# FIRESTORE_EMULATOR_HOST=localhost:8080
# FIREBASE_AUTH_EMULATOR_HOST=localhost:9099
RAG_SERVICE_URL=https://your-rag-service-url.com
RAG_TOKEN=YOUR_STRONG_RANDOM_TOKEN_HERE
INTERNAL_TOKEN=YOUR_STRONG_RANDOM_TOKEN_HERE
ALLOWED_ORIGINS=https://yourapp.com,https://yourdomain.com
```

Generate secure tokens:
```bash
# On Windows (PowerShell)
-join ((48..57) + (65..90) + (97..122) | Get-Random -Count 32 | % {[char]$_})

# Or online: https://www.random.org/strings/
```

---

## Mobile App Configuration

Update your mobile app's Firebase config:

```typescript
// app/config/firebase.ts
import { initializeApp } from 'firebase/app';
import { getAuth, connectAuthEmulator } from 'firebase/auth';
import { getFirestore, connectFirestoreEmulator } from 'firebase/firestore';

const firebaseConfig = {
  apiKey: "YOUR_API_KEY",
  authDomain: "mindfull-app.firebaseapp.com",
  projectId: "mindfull-app",
  storageBucket: "mindfull-app.appspot.com",
  messagingSenderId: "123456789",
  appId: "1:123456789:web:abcdef"
};

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app);

// For local development, connect to emulators
if (__DEV__) {
  connectAuthEmulator(auth, 'http://localhost:9099');
  connectFirestoreEmulator(db, 'localhost', 8080);
}

export { app, auth, db };
```

---

## Handling File Uploads Without Storage

### Profile Pictures

**Option 1: Disable feature**
```typescript
// Hide upload button in UI
const STORAGE_ENABLED = false;
```

**Option 2: Use Cloudinary**
```typescript
import { upload } from 'cloudinary-react-native';

const uploadProfilePic = async (imageUri: string) => {
  const result = await upload(imageUri, {
    upload_preset: 'profile_pics',
    cloud_name: 'your_cloud_name'
  });
  
  // Save URL to Firestore
  await updateDoc(doc(db, 'users', userId), {
    profilePicUrl: result.secure_url
  });
};
```

**Option 3: Base64 (for small images only)**
```typescript
const uploadProfilePic = async (imageUri: string) => {
  // Resize and compress first!
  const compressed = await ImageManipulator.manipulateAsync(
    imageUri,
    [{ resize: { width: 200 } }],
    { compress: 0.7, format: SaveFormat.JPEG }
  );
  
  const base64 = await FileSystem.readAsStringAsync(compressed.uri, {
    encoding: FileSystem.EncodingType.Base64,
  });
  
  // Store in Firestore (careful with size!)
  await updateDoc(doc(db, 'users', userId), {
    profilePicBase64: `data:image/jpeg;base64,${base64}`
  });
};
```

### Document Uploads (for crisis escalation, etc.)

**Option 1: Use external service**
- Cloudinary, ImgBB, or similar
- Store URLs in Firestore

**Option 2: Disable until Blaze upgrade**
```typescript
const DOCUMENT_UPLOAD_ENABLED = false;
```

---

## Spark Plan Limitations & Workarounds

| Feature | Limitation | Workaround |
|---------|-----------|------------|
| **Cloud Storage** | Not available | Use Cloudinary, ImgBB, or Base64 |
| **Firestore Reads** | 50K/day | Cache data in app, use pagination |
| **Firestore Writes** | 20K/day | Batch writes, debounce updates |
| **Cloud Functions** | Not available | Use your own backend (FastAPI) ✅ |
| **Hosting** | 10GB/month | Sufficient for most apps |

---

## When to Upgrade to Blaze

Upgrade when you need:
- ✅ Cloud Storage for files
- ✅ Cloud Functions
- ✅ More than 50K Firestore reads/day
- ✅ Integration with Google Cloud services

**Blaze Plan Costs**:
- Free tier included (same as Spark)
- Pay only for usage beyond free tier
- Storage: $0.026/GB/month
- Typical cost for small app: **$0-5/month**

---

## Quick Reference

### Local Development URLs
- Firebase UI: http://localhost:4000
- Core API: http://localhost:8000/docs
- RAG Service: http://localhost:8001
- Auth Emulator: http://localhost:9099
- Firestore Emulator: http://localhost:8080

### Test Accounts
- **Counsellor**: counsellor@mindfull.com / Test1234!

### Useful Commands
```bash
# Start emulators (Auth + Firestore only)
cd backend && start-emulators.bat

# Start Core API
cd backend && start-core-api.bat

# Start RAG Service
cd backend && start-rag-service.bat

# Seed database
cd backend && seed-database.bat

# Deploy to Firebase
firebase deploy --only firestore

# View logs
firebase emulators:export ./emulator-data
```

---

## Need Help?

- Check `backend/README.md` for implementation details
- View API docs at http://localhost:8000/docs when running
- Firebase documentation: https://firebase.google.com/docs

---

**Last Updated**: 2026-11-03
**Plan**: Spark (Free)
**Storage**: Disabled (requires Blaze)
