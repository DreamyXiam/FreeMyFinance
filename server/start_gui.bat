@echo off
cd /d "%~dp0"

if not exist ".venv\Scripts\python.exe" (
    echo [1/3] Creating Python virtual environment .venv ...
    where py >nul 2>nul
    if not errorlevel 1 (
        py -m venv .venv
    ) else (
        python -m venv .venv
    )
    if errorlevel 1 (
        echo [ERROR] Python 3.10+ not found. Please install Python.
        pause
        exit /b 1
    )
)

".venv\Scripts\python.exe" -c "import fastapi, uvicorn, cryptography, pydantic" >nul 2>nul
if errorlevel 1 (
    echo [2/3] Installing Python dependencies ...
    ".venv\Scripts\python.exe" -m pip install -r requirements.txt
    if errorlevel 1 (
        echo [ERROR] Failed to install dependencies.
        pause
        exit /b 1
    )
)

if not exist ".env" (
    copy ".env.example" ".env" >nul
)

echo [3/3] Checking GUI startup ...
".venv\Scripts\python.exe" -c "import tkinter, app, server_gui" > "gui_check.log" 2>&1
if errorlevel 1 (
    echo.
    echo [ERROR] Failed to load server_gui.py:
    type "gui_check.log"
    echo.
    pause
    exit /b 1
)
del /q "gui_check.log" >nul 2>nul

start "" ".venv\Scripts\pythonw.exe" "server_gui.py"
exit /b 0
