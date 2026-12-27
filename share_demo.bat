@echo off
REM Double-click this to run the bot AND publish a link other people can open.
REM
REM Deliberately SEPARATE from run_demo.bat rather than a flag on it.
REM run_demo.bat is local-only and exposes nothing. Putting the laptop on the
REM public internet should be a deliberate double-click, never a side effect
REM of starting the demo.
cd /d "%~dp0"
title Factory Accident Support Bot - PUBLIC LINK

REM The reserved domain for this machine's ngrok account. Passed explicitly
REM rather than letting a bare "ngrok http 8010" return whatever it returns:
REM if the reservation is ever lost, ngrok fails loudly with ERR_NGROK_320
REM instead of quietly serving a different URL than the one written down.
set "NGROK_DOMAIN=pedigree-hacksaw-renovate.ngrok-free.dev"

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
REM Every one of these has actually failed at least once on this project.
REM They are checked HERE, before an audience is watching, because the symptom
REM of each appears several minutes later and looks like a different bug.

if not exist ".env" (
    echo   FAIL: .env not found in this folder.
    echo         Copy .env.example to .env and fill it in first.
    echo.
    pause
    exit /b 1
)
echo   [x] .env present

REM Accept a key from EITHER place. config.load_env lets an existing
REM environment variable win over .env, so a working setup can have the key
REM exported and nothing in the file - refusing to start on that would block
REM a demo that would have run fine. run_demo.bat warns and continues here;
REM this one only hard-fails when BOTH sources are empty.
set "KEY_OK="
findstr /b /c:"GROQ_API_KEY=gsk_" .env >nul 2>&1 && set "KEY_OK=.env"
if not defined KEY_OK if defined GROQ_API_KEY set "KEY_OK=environment"
if not defined KEY_OK (
    echo   FAIL: no Groq key in .env or the environment.
    echo         Without it every answer becomes a handoff, not a real answer.
    echo.
    pause
    exit /b 1
)
echo   [x] Groq key present  ^(from %KEY_OK%^)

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

REM Port 8010 already taken is the likeliest failure in the real scenario:
REM you double-click run_demo.bat, then think "I need the link too" and
REM double-click this. Without this check uvicorn dies on WinError 10048
REM immediately BELOW a banner that has just told the room to open a URL.
%PY% -c "import socket,sys; s=socket.socket(); r=s.connect_ex(('127.0.0.1',8010)); s.close(); sys.exit(0 if r else 1)" >nul 2>&1
if errorlevel 1 (
    echo   FAIL: something is already listening on port 8010.
    echo         You probably have run_demo.bat open already. Close that
    echo         window first, then run this one.
    echo.
    pause
    exit /b 1
)
echo   [x] port 8010 free

REM A free ngrok account gets ONE agent session. A tunnel left over from a
REM previous run - closing the window with the X leaves it behind, see the
REM note at the end - makes this run fail with ERR_NGROK_108. Catch it here
REM rather than letting it surface as "the link does not work".
tasklist /fi "imagename eq ngrok.exe" /fo csv /nh 2>nul | findstr /i "ngrok.exe" >nul 2>&1
if not errorlevel 1 (
    echo   FAIL: an ngrok tunnel is already running on this machine.
    echo         A free account allows only one. Close the "ngrok tunnel"
    echo         window, or run:  taskkill /im ngrok.exe /f
    echo.
    pause
    exit /b 1
)
echo   [x] no tunnel already running
echo.

REM ---- Tunnel ----
REM Started through PowerShell purely to capture the PID. "start" gives no way
REM to learn it, and the cleanup at the end must kill THIS ngrok and not any
REM other one - the Meta webhook may be served by a second agent, and killing
REM it by image name would take that down silently.
echo   Opening the public tunnel...
set "NGROK_PID="
for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "(Start-Process ngrok -ArgumentList 'http','--url=%NGROK_DOMAIN%','8010' -WindowStyle Minimized -PassThru).Id" 2^>nul`) do set "NGROK_PID=%%P"

REM Ask ngrok's own API what it got, rather than printing NGROK_DOMAIN blind.
REM If the reservation failed, the agent is dead and this correctly reports
REM nothing - printing a URL that turned out to be wrong in front of an
REM audience is exactly the failure this script exists to prevent.
REM Filtered on the tunnel forwarding to :8010, not tunnels[0]: with another
REM agent present the web API can be a different one's.
set "PUBURL="
for /l %%i in (1,1,15) do (
    if not defined PUBURL (
        for /f "usebackq delims=" %%U in (`%PY% -c "import json,urllib.request as u; d=json.load(u.urlopen('http://127.0.0.1:4040/api/tunnels',timeout=3)); print(next(t['public_url'] for t in d['tunnels'] if t['config']['addr'].endswith(':8010') and t['public_url'].startswith('https')))" 2^>nul`) do set "PUBURL=%%U"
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
echo   Your own screen:  http://localhost:8010
echo   Status:           http://localhost:8010/health
echo.
echo   Startup takes up to about 30 seconds while the embedding
echo   model loads. The browser opens once it is really ready.
echo   Every question after that is about 3 seconds.
echo.
echo   TO STOP CLEANLY: press Ctrl-C here, then answer N.
echo   Closing this window with the X leaves the tunnel running -
echo   batch cannot catch that - so if you do, close the minimised
echo   "ngrok tunnel" window too, or the link stays live.
echo ============================================================
echo.

REM Poll for the server instead of guessing at it. This was "timeout /t 18",
REM a fixed sleep. Measured 27 Dec 2026: a cold start took 30s, so the browser
REM opened 12s early onto a dead port, and the page then said "Something went
REM wrong reaching the server" - which reads as a broken bot rather than a slow
REM one. Polling also opens the browser sooner when the model is already
REM cached. The probe uses 127.0.0.1, not localhost: uvicorn binds IPv4 only,
REM while localhost resolves to ::1 first, so the probe spends 2284ms on a
REM dead IPv6 attempt before falling back - against 22ms straight to IPv4
REM (measured 27 Dec 2026). The browser is still sent to localhost, which
REM handles the fallback itself and is the friendlier address to read out.
start "" /min powershell -NoProfile -Command "for($i=0;$i -lt 150;$i++){ try{ $null = Invoke-WebRequest -Uri 'http://127.0.0.1:8010/health' -TimeoutSec 2 -UseBasicParsing; Start-Process 'http://localhost:8010'; break } catch { Start-Sleep -Milliseconds 400 } }"

%PY% -m uvicorn server:app --port 8010

REM uvicorn has returned, so this window is closing. Take the tunnel with it -
REM otherwise the laptop stays publicly reachable with nothing behind it.
REM By PID, never by image name: see the note above.
echo.
echo   Server stopped. Closing the tunnel.
if defined NGROK_PID taskkill /pid %NGROK_PID% /f >nul 2>&1
pause
