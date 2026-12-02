@echo off
rem Builds the standalone game: build\Jetbrawl\Jetbrawl.exe and build\Jetbrawl-win64.zip.
rem Needs Godot's export templates for the installed version (Editor > Manage Export Templates,
rem or unpack the official .tpz into %APPDATA%\Godot\export_templates\<version>).
setlocal
set "GODOT_EXE="
for /f "delims=" %%G in ('dir /b /s "%LOCALAPPDATA%\Microsoft\WinGet\Packages\Godot_v*_console.exe" 2^>nul') do set "GODOT_EXE=%%G"
if not defined GODOT_EXE for /f "delims=" %%G in ('where godot_console 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
if not defined GODOT_EXE (
  echo Godot 4 was not found. Install it with:  winget install GodotEngine.GodotEngine
  exit /b 1
)
if exist "%~dp0build\Jetbrawl" rmdir /s /q "%~dp0build\Jetbrawl"
mkdir "%~dp0build\Jetbrawl"
"%GODOT_EXE%" --headless --path "%~dp0." --import >nul 2>&1
"%GODOT_EXE%" --headless --path "%~dp0." --export-release "Windows Desktop" "%~dp0build\Jetbrawl\Jetbrawl.exe" >nul 2>&1
if not exist "%~dp0build\Jetbrawl\Jetbrawl.exe" (
  echo The export failed. Are the export templates installed?
  exit /b 1
)
copy /y "%~dp0tools\dist_readme.txt" "%~dp0build\Jetbrawl\README.txt" >nul
if exist "%~dp0build\Jetbrawl-win64.zip" del "%~dp0build\Jetbrawl-win64.zip"
rem Windows' own tar writes a proper zip; PowerShell 5's Compress-Archive writes backslash paths.
"%SystemRoot%\System32\tar.exe" -a -cf "%~dp0build\Jetbrawl-win64.zip" -C "%~dp0build" Jetbrawl
if not exist "%~dp0build\Jetbrawl-win64.zip" (
  echo The exe was built, but zipping it failed.
  exit /b 1
)
echo.
echo Built build\Jetbrawl\Jetbrawl.exe and build\Jetbrawl-win64.zip
