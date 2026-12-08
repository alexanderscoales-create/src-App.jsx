@echo off
rem Drag a video file onto this icon. It asks for a campaign name (from clipper.toml),
rem makes the clips, then opens the output folder.
setlocal
set "VIDEO=%~1"
cd /d "%~dp0.."
if "%VIDEO%"=="" goto novideo
if not exist ".venv\Scripts\python.exe" goto nosetup

echo Video: %VIDEO%
echo.
echo Campaigns in clipper.toml are the [campaigns.NAME] sections.
set "CAMPAIGN="
set /p "CAMPAIGN=Campaign name (press Enter for none): "
if "%CAMPAIGN%"=="" goto nocampaign
".venv\Scripts\python.exe" -m clipper "%VIDEO%" --campaign "%CAMPAIGN%"
goto done

:nocampaign
".venv\Scripts\python.exe" -m clipper "%VIDEO%"

:done
echo.
echo Finished. Opening the output folder. Post each clip, then paste the link into clips.csv (posted_url).
if exist "output" start "" "output"
pause
exit /b 0

:novideo
echo Drag a video file onto "Make Clips.bat" (don't double-click it).
pause
exit /b 1

:nosetup
echo Run windows\setup.bat once first.
pause
exit /b 1
