@echo off
rem Builds the Mac version: build\Jetbrawl-macos.zip, holding Jetbrawl.app (Apple Silicon and Intel).
rem Needs Godot's macOS export template (macos.zip in %APPDATA%\Godot\export_templates\<version>).
rem The app gets an ad-hoc signature, which is what can be done without an Apple developer account:
rem it runs, but macOS asks the player to confirm it once (see README.md, "Mac").
setlocal
set "GODOT_EXE="
for /f "delims=" %%G in ('dir /b /s "%LOCALAPPDATA%\Microsoft\WinGet\Packages\Godot_v*_console.exe" 2^>nul') do set "GODOT_EXE=%%G"
if not defined GODOT_EXE for /f "delims=" %%G in ('where godot_console 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
if not defined GODOT_EXE (
  echo Godot 4 was not found. Install it with:  winget install GodotEngine.GodotEngine
  exit /b 1
)
if not exist "%~dp0build" mkdir "%~dp0build"
if exist "%~dp0build\Jetbrawl-macos.zip" del "%~dp0build\Jetbrawl-macos.zip"
"%GODOT_EXE%" --headless --path "%~dp0." --import >nul 2>&1
"%GODOT_EXE%" --headless --path "%~dp0." --export-release "macOS" "%~dp0build\Jetbrawl-macos.zip" >"%~dp0build\mac_export.log" 2>&1
if not exist "%~dp0build\Jetbrawl-macos.zip" (
  echo The Mac export failed. The last lines of build\mac_export.log:
  powershell -NoProfile -Command "Get-Content -Tail 8 '%~dp0build\mac_export.log'"
  exit /b 1
)
echo.
echo Built build\Jetbrawl-macos.zip
