@echo off
REM Double-click this to run the bot AND publish a link other people can open.
REM
REM Deliberately SEPARATE from run_demo.bat rather than a flag on it.
REM run_demo.bat is local-only and exposes nothing. Putting the laptop on the
REM public internet should be a deliberate double-click, never a side effect
REM of starting the demo.
cd /d "%~dp0"
title Factory Accident Support Bot - PUBLIC LINK

REM ---- Interpreter ----
REM Same probe as run_demo.bat. This used to hardcode "py -3.11" and the stack
REM later ended up under 3.14 instead - the server then started, served the
REM page, and failed on every question at retrieval, which reads as a broken
REM bot rather than a missing wheel.
set "PY="
for %%V in (3.11 3.12 3.13 3.14) do (
    if not defined PY (
        py -%%V -c "import chromadb" >nul 2>&1 && set "PY=py -%%V"
    )
)
if not defined PY (
    python -c "import chromadb" >nul 2>&1 && set "PY=python"
)
if not defined PY (
    echo.
    echo   STOP: no Python on this machine has chromadb installed.
    echo   Install it with:  py -3.14 -m pip install chromadb sentence-transformers
    echo.
    pause
    exit /b 1
)

echo ============================================================
echo   Factory Accident Support Bot  --  pre-flight
echo ============================================================
echo.
echo   [x] interpreter  %PY%

REM ---- Pre-flight ----
REM Every one of these has actually failed at least once during this project.
REM They are checked HERE, before an audience is watching, because the symptom
REM of each one appears several minutes later and looks like a different bug.

if not exist ".env" (
    echo   FAIL: .env not found in this folder.
    echo         Copy .env.example to .env and fill it in first.
    echo.
    pause
    exit /b 1
)
echo   [x] .env present

findstr /b /c:"GROQ_API_KEY=gsk_" .env >nul 2>&1
if errorlevel 1 (
    echo   FAIL: no Groq key in .env.
    echo         Without it every answer becomes a handoff, not a real answer.
    echo.
    pause
    exit /b 1
)
echo   [x] Groq key present

REM The index is the quiet one. With no chroma\ the server starts fine, serves
REM the page fine, and then raises "Collection does not exist" on the first
REM question - which looks like the bot is broken rather than unbuilt.
if not exist "chroma\" (
    echo   FAIL: no chroma\ folder - the index has not been built.
    echo         Build it with:  %PY% ingest.py
    echo.
    pause
    exit /b 1
)
echo   [x] index built

where ngrok >nul 2>&1
if errorlevel 1 (
    echo   FAIL: ngrok is not on PATH.
    echo         Use run_demo.bat instead for a local-only demo.
    echo.
    pause
    exit /b 1
)
echo   [x] ngrok present
echo.

REM ---- Tunnel ----
REM ngrok starts first so the public URL is known before uvicorn blocks.
echo   Opening the public tunnel...
start "ngrok tunnel" /min ngrok http 8000

REM Give the tunnel a moment, then ask ngrok's local API what URL it got.
REM Read rather than hardcoded: a free account's domain is stable in practice,
REM but printing a URL that turned out to be wrong in front of an audience is
REM exactly the failure this script exists to prevent.
set "PUBURL="
for /l %%i in (1,1,15) do (
    if not defined PUBURL (
        for /f "usebackq delims=" %%U in (`%PY% -c "import json,urllib.request;print(json.load(urllib.request.urlopen('http://127.0.0.1:4040/api/tunnels'))['tunnels'][0]['public_url'])" 2^>nul`) do set "PUBURL=%%U"
        if not defined PUBURL ping -n 2 127.0.0.1 >nul
    )
)

echo.
echo ============================================================
if defined PUBURL (
    echo   SHARE THIS LINK:
    echo.
    echo       %PUBURL%
    echo.
    echo   Visitors see an ngrok warning page first and must click
    echo   "Visit Site". That is normal on the free plan and cannot
    echo   be turned off. Click through it once yourself before you
    echo   share the link, so nobody is surprised by it.
) else (
    echo   The tunnel did not report a URL.
    echo   Check the minimised "ngrok tunnel" window for the reason.
    echo   The local demo below still works either way.
)
echo ------------------------------------------------------------
echo   Your own screen:  http://localhost:8000
echo   Status:           http://localhost:8000/health
echo.
echo   First question takes about 15 seconds while the embedding
echo   model loads. Every one after that is about 3 seconds.
echo.
echo   Leave this window OPEN. Closing it stops the bot and the link.
echo ============================================================
echo.

REM Open the local page once the server has had time to come up.
start "" cmd /c "timeout /t 18 >nul & start http://localhost:8000"

%PY% -m uvicorn server:app --port 8000

REM uvicorn has returned, so this window is closing. Take the tunnel with it -
REM otherwise the laptop stays publicly reachable with nothing behind it.
echo.
echo   Server stopped. Closing the tunnel.
taskkill /im ngrok.exe /f >nul 2>&1
pause
