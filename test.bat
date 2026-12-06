@echo off
rem Runs the simulation tests and the input self-test, both without opening a window.
setlocal
set "GODOT_EXE="
for /f "delims=" %%G in ('dir /b /s "%LOCALAPPDATA%\Microsoft\WinGet\Packages\Godot_v*_console.exe" 2^>nul') do set "GODOT_EXE=%%G"
if not defined GODOT_EXE for /f "delims=" %%G in ('where godot_console 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
if not defined GODOT_EXE (
  echo Godot 4 was not found. Install it with:  winget install GodotEngine.GodotEngine
  exit /b 1
)
"%GODOT_EXE%" --headless --path "%~dp0." --import >nul 2>&1
"%GODOT_EXE%" --headless --path "%~dp0." -s res://tests/run_tests.gd || exit /b 1
"%GODOT_EXE%" --headless --path "%~dp0." -- --selftest --bots=0 --seed=3 --spawn=0 || exit /b 1
"%GODOT_EXE%" --headless --path "%~dp0." -- --padtest --bots=0 --seed=3 --spawn=0 || exit /b 1
echo.
echo All checks passed.
