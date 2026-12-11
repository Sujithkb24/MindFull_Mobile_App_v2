@echo off
echo ================================
echo MindFull Backend Setup Helper
echo ================================
echo.
echo This will help you start all backend services.
echo You'll need 3 separate terminal windows.
echo.
echo Prerequisites:
echo [✓] Python 3.14.0
echo [✓] Node.js v24.22.0
echo [✓] Firebase CLI 15.15.0
echo.
echo ================================
echo Step 1: Start Firebase Emulators
echo ================================
echo.
echo Open a NEW terminal and run:
echo   cd "%~dp0firebase"
echo   firebase emulators:start --only auth,firestore,storage
echo.
echo Press any key when emulators are running (you'll see "All emulators ready!")...
pause >nul
echo.
echo ================================
echo Step 2: Setup Core API
echo ================================
echo.
cd "%~dp0core-api"
echo Checking for virtual environment...
if not exist venv (
    echo Creating Python virtual environment...
    python -m venv venv
)
echo.
echo Activating virtual environment...
call venv\Scripts\activate.bat
echo.
echo Installing dependencies...
pip install -r requirements.txt
echo.
echo Setting environment variables...
set FIRESTORE_EMULATOR_HOST=localhost:8080
set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099
echo.
echo ================================
echo Step 3: Seeding Database
echo ================================
echo.
echo This will populate the database with initial data...
python manage.py seed all
echo.
echo ================================
echo Step 4: Create Test Counsellor
echo ================================
echo.
python manage.py counsellor create counsellor@mindfull.com "Dr. Test Counsellor" --password Test1234! --on-duty
echo.
echo Credentials saved:
echo   Email: counsellor@mindfull.com
echo   Password: Test1234!
echo.
echo ================================
echo Step 5: Start Core API
echo ================================
echo.
echo Open a NEW terminal and run:
echo   cd "%~dp0core-api"
echo   call venv\Scripts\activate.bat
echo   set FIRESTORE_EMULATOR_HOST=localhost:8080
echo   set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099
echo   uvicorn app.main:app --reload --port 8000
echo.
echo Press any key to continue to RAG service setup...
pause >nul
echo.
echo ================================
echo Step 6: Setup RAG Service
echo ================================
echo.
cd "%~dp0rag-service"
echo Checking for virtual environment...
if not exist venv (
    echo Creating Python virtual environment...
    python -m venv venv
)
echo.
echo Activating virtual environment...
call venv\Scripts\activate.bat
echo.
echo Installing dependencies...
pip install -r requirements.txt
echo.
echo ================================
echo Step 7: Start RAG Service
echo ================================
echo.
echo Open a NEW terminal and run:
echo   cd "%~dp0rag-service"
echo   call venv\Scripts\activate.bat
echo   uvicorn app.main:app --port 8001
echo.
echo ================================
echo Setup Complete!
echo ================================
echo.
echo You should now have 3 services running:
echo   1. Firebase Emulators - http://localhost:4000
echo   2. Core API - http://localhost:8000/docs
echo   3. RAG Service - http://localhost:8001
echo.
echo Press any key to exit...
pause >nul
