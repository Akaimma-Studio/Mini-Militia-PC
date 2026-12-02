@echo off
rem Starts Jetbrawl. Extra options go after the script name, e.g.  play.bat --bots=5
setlocal
set "GODOT_EXE="
for /f "delims=" %%G in ('where godot 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
if not defined GODOT_EXE for /f "delims=" %%G in ('dir /b /s "%LOCALAPPDATA%\Microsoft\WinGet\Packages\Godot_v*_win64.exe" 2^>nul') do set "GODOT_EXE=%%G"
if not defined GODOT_EXE (
  echo Godot 4 was not found. Install it with:  winget install GodotEngine.GodotEngine
  pause
  exit /b 1
)
if not exist "%~dp0.godot" "%GODOT_EXE%" --headless --path "%~dp0." --import
start "" "%GODOT_EXE%" --path "%~dp0." -- %*
