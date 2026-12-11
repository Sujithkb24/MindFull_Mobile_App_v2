# Firebase Configuration Guide

## Step 1: Store Your Firebase Config

You mentioned you have the Firebase config. It should look like this:

```javascript
const firebaseConfig = {
  apiKey: "AIza...",
  authDomain: "your-project.firebaseapp.com",
  projectId: "your-project-id",
  storageBucket: "your-project.appspot.com",
  messagingSenderId: "123456789",
  appId: "1:123456789:web:abcdef"
};
```

---

## Step 2: Next Steps - Choose Your Path

### Option A: You Already Have a Mobile App

If you have a mobile app in a separate directory:

1. **Create Firebase config file** in your mobile app:

**For React Native/Expo:**
```typescript
// app/config/firebase.ts (or src/config/firebase.ts)
import { initializeApp } from 'firebase/app';
import { getAuth, connectAuthEmulator } from 'firebase/auth';
import { getFirestore, connectFirestoreEmulator } from 'firebase/firestore';
import Constants from 'expo-constants';

const firebaseConfig = {
  apiKey: "YOUR_API_KEY",
  authDomain: "your-project.firebaseapp.com",
  projectId: "your-project-id",
  storageBucket: "your-project.appspot.com",
  messagingSenderId: "123456789",
  appId: "1:123456789:web:abcdef"
};

// Initialize Firebase
const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app);

// Connect to emulators in development
const isDevelopment = Constants.expoConfig?.extra?.development || __DEV__;

if (isDevelopment) {
  // Use your computer's IP address if testing on physical device
  // Use 'localhost' if testing on emulator/simulator
  const host = 'localhost'; // or '192.168.x.x' for physical device
  
  connectAuthEmulator(auth, `http://${host}:9099`, { disableWarnings: true });
  connectFirestoreEmulator(db, host, 8080);
}

export { app, auth, db };
```

2. **Install Firebase dependencies:**
```bash
npm install firebase
# or
yarn add firebase
```

3. **Create API client** to connect to your backend:
```typescript
// app/services/api.ts
import { auth } from '../config/firebase';

const API_BASE_URL = __DEV__ 
  ? 'http://localhost:8000/api/v1'  // or your computer IP for physical device
  : 'https://your-production-api.com/api/v1';

export const api = {
  async register(email: string, password: string, name: string) {
    const response = await fetch(`${API_BASE_URL}/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, name, language: 'en', role: 'student' })
    });
    return response.json();
  },
  
  async login(email: string, password: string) {
    const response = await fetch(`${API_BASE_URL}/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password })
    });
    return response.json();
  },
  
  async getProfile() {
    const token = await auth.currentUser?.getIdToken();
    const response = await fetch(`${API_BASE_URL}/profile`, {
      headers: { 'Authorization': `Bearer ${token}` }
    });
    return response.json();
  }
};
```

---

### Option B: You Need to Create a Mobile App

If you don't have a mobile app yet, let me help you create one:

**1. React Native with Expo (Recommended - Easier)**
```bash
npx create-expo-app mindfull-app --template blank-typescript
cd mindfull-app
npm install firebase
```

**2. React Native CLI (More control)**
```bash
npx react-native init MindfullApp --template react-native-template-typescript
cd MindfullApp
npm install firebase
```

**3. Flutter**
```bash
flutter create mindfull_app
cd mindfull_app
flutter pub add firebase_core firebase_auth cloud_firestore
```

---

## Step 3: Update Backend to Use Your Firebase Project

Right now, your backend is configured for local emulators. You need to connect it to your actual Firebase project for production.

### Get Service Account Key (for Backend)

1. Go to [Firebase Console](https://console.firebase.google.com/)
2. Select your project
3. Go to **Project Settings** ⚙️ → **Service accounts**
4. Click **"Generate new private key"**
5. Click **"Generate key"** (downloads JSON file)
6. Save it as `serviceAccountKey.json` (⚠️ **NEVER commit to git!**)

### Add Service Account to Backend

```bash
# Create a secure directory
cd "D:\Mindfull Mobile App\backend\core-api"
mkdir -p config
# Copy your serviceAccountKey.json to: backend/core-api/config/serviceAccountKey.json
```

### Update .gitignore

```bash
cd "D:\Mindfull Mobile App\backend"
echo "config/serviceAccountKey.json" >> .gitignore
echo "serviceAccountKey.json" >> .gitignore
echo "*.json" >> core-api/config/.gitignore
```

---

## Step 4: Start Your Backend Services

Now that you have Firebase configured, let's start the backend:

### For Local Development (Using Emulators)

Open **3 terminals**:

**Terminal 1 - Firebase Emulators:**
```bash
cd "D:\Mindfull Mobile App\backend"
start-emulators.bat
```
Wait for "✔ All emulators ready!"

**Terminal 2 - Core API:**
```bash
cd "D:\Mindfull Mobile App\backend"
start-core-api.bat
```
Wait for "Application startup complete"

**Terminal 3 - RAG Service:**
```bash
cd "D:\Mindfull Mobile App\backend"
start-rag-service.bat
```

### Seed the Database (First Time Only)

Open **Terminal 4** (or reuse one after services start):
```bash
cd "D:\Mindfull Mobile App\backend"
seed-database.bat
```

---

## Step 5: Test Your Setup

### Test Backend API

Open http://localhost:8000/docs in your browser

Try the **POST /api/v1/register** endpoint:
```json
{
  "email": "test@example.com",
  "password": "Test1234!",
  "name": "Test User",
  "language": "en",
  "role": "student"
}
```

### Test Firebase Connection

1. Go to http://localhost:4000 (Firebase Emulator UI)
2. Click **Authentication**
3. You should see the user you just created

---

## Step 6: Connect Mobile App to Backend

### For Development (Local Backend)

If testing on **Android Emulator** or **iOS Simulator**:
```typescript
const API_BASE_URL = 'http://localhost:8000/api/v1';
const FIREBASE_EMULATOR_HOST = 'localhost';
```

If testing on **Physical Device**:
```typescript
// Find your computer's IP address:
// Windows: Run 'ipconfig' in command prompt, look for IPv4 Address
// macOS/Linux: Run 'ifconfig' in terminal

const API_BASE_URL = 'http://192.168.x.x:8000/api/v1'; // Replace with your IP
const FIREBASE_EMULATOR_HOST = '192.168.x.x'; // Same IP
```

### For Production

```typescript
const API_BASE_URL = 'https://your-production-api.com/api/v1';
// Don't connect to emulators - use real Firebase
```

---

## What You Have Now

✅ **Firebase Project Created** (with your config)  
✅ **Backend Code** (FastAPI + RAG Service)  
✅ **Firebase Emulators** (for local testing)  
✅ **Startup Scripts** (easy to run services)  

## What You Need Next

Choose ONE:

### A. If you have a mobile app:
→ **Tell me the path to your mobile app** and I'll help integrate Firebase

### B. If you need to create a mobile app:
→ **Tell me which framework** (React Native/Expo, Flutter, etc.) and I'll help set it up

### C. If you just want to test the backend first:
→ **Start the services now** and test with the API docs at localhost:8000/docs

---

## Quick Commands Reference

```bash
# Start everything (3 separate terminals)
cd "D:\Mindfull Mobile App\backend"
start-emulators.bat     # Terminal 1
start-core-api.bat      # Terminal 2  
start-rag-service.bat   # Terminal 3

# Seed database (first time only)
seed-database.bat

# Test URLs
# Firebase UI: http://localhost:4000
# API Docs: http://localhost:8000/docs
# RAG Service: http://localhost:8001
```

---

## Next Step?

**What would you like to do now?**

1. ✅ Start the backend services and test them
2. 📱 Set up/integrate the mobile app with Firebase
3. 🔐 Configure production deployment
4. 📝 Create a test user and try authentication

Let me know and I'll guide you through it!
