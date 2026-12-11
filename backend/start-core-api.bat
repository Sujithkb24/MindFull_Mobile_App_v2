@echo off
echo Starting Core API Service...
echo.
cd /d "%~dp0core-api"

if not exist venv (
    echo Creating virtual environment...
    python -m venv venv
)

call venv\Scripts\activate.bat

echo Installing/updating dependencies...
pip install -r requirements.txt

echo.
echo Setting environment variables...
set FIRESTORE_EMULATOR_HOST=localhost:8080
set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099

echo.
echo Starting Core API on port 8000...
echo API Docs will be at: http://localhost:8000/docs
echo.
uvicorn app.main:app --reload --port 8000
