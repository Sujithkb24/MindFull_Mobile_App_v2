@echo off
echo Starting Firebase Emulators (Spark Plan - No Storage)...
echo.
cd /d "%~dp0firebase"
firebase emulators:start --only auth,firestore
