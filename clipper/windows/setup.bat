@echo off
rem One-time setup: creates a private Python environment and installs clipper's extras.
cd /d "%~dp0.."
where python >nul 2>nul
if errorlevel 1 goto nopython
where ffmpeg >nul 2>nul
if errorlevel 1 goto noffmpeg
if not exist ".venv\Scripts\python.exe" python -m venv .venv
".venv\Scripts\python.exe" -m pip install --upgrade pip
".venv\Scripts\python.exe" -m pip install -r requirements.txt
echo.
echo Setup done. Now drag a video onto "Make Clips.bat".
pause
exit /b 0

:nopython
echo Python was not found. In PowerShell run:  winget install --id Python.Python.3.12
echo Then close this window, reopen, and run setup.bat again.
pause
exit /b 1

:noffmpeg
echo ffmpeg was not found. In PowerShell run:  winget install --id Gyan.FFmpeg
echo Then close this window, reopen, and run setup.bat again.
pause
exit /b 1
