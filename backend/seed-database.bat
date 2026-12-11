@echo off
echo Seeding Database...
echo.
echo Make sure Firebase emulators are running first!
echo.
cd /d "%~dp0core-api"

if not exist venv (
    echo ERROR: Virtual environment not found!
    echo Please run start-core-api.bat first to set up the environment.
    pause
    exit /b 1
)

call venv\Scripts\activate.bat

set FIRESTORE_EMULATOR_HOST=localhost:8080
set FIREBASE_AUTH_EMULATOR_HOST=localhost:9099

echo.
echo Seeding all data...
python manage.py seed all

echo.
echo Creating test counsellor account...
python manage.py counsellor create counsellor@mindfull.com "Dr. Test Counsellor" --password Test1234! --on-duty

echo.
echo ================================
echo Seeding Complete!
echo ================================
echo.
echo Test Counsellor Credentials:
echo   Email: counsellor@mindfull.com
echo   Password: Test1234!
echo.
pause
