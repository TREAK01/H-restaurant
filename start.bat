@echo off
setlocal
cd /d "%~dp0" || exit /b 1
chcp 65001 >nul
if exist "%~dp0Hejiali.exe" goto portable
if exist "server\.venv-start\Scripts\python.exe" goto existing
where py.exe >nul 2>nul
if not errorlevel 1 (
    py -3 -X utf8 server\bootstrap.py %*
    goto done
)
where python.exe >nul 2>nul
if errorlevel 1 (
    echo Python 3.12+ is required for the source edition. Use the portable ZIP instead.
    pause
    exit /b 1
)
python -X utf8 server\bootstrap.py %*
goto done
:existing
"server\.venv-start\Scripts\python.exe" -X utf8 server\bootstrap.py %*
goto done
:portable
"%~dp0Hejiali.exe" %*
:done
set "rc=%errorlevel%"
if not "%rc%"=="0" if "%~1"=="" pause
exit /b %rc%
