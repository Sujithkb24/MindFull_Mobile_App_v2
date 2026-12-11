@echo off
echo Starting RAG Service...
echo.
cd /d "%~dp0rag-service"

if not exist venv (
    echo Creating virtual environment...
    python -m venv venv
)

call venv\Scripts\activate.bat

echo Installing/updating dependencies...
pip install -r requirements.txt

echo.
echo Starting RAG Service on port 8001...
echo.
uvicorn app.main:app --port 8001
