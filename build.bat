@echo off
rem Builds the standalone game: build\Jetbrawl-win64.zip (the thing to send people) and an
rem unpacked copy in build\Jetbrawl.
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

rem Everything is built in a staging folder that nothing runs from. Exporting straight over
rem build\Jetbrawl fails without a word when that copy of the game happens to be open.
set "STAGE=%~dp0build\stage"
if exist "%STAGE%" rmdir /s /q "%STAGE%"
if exist "%STAGE%" (
  echo Could not clear %STAGE%. Is something in it open?
  exit /b 1
)
mkdir "%STAGE%\Jetbrawl"
"%GODOT_EXE%" --headless --path "%~dp0." --import >nul 2>&1
"%GODOT_EXE%" --headless --path "%~dp0." --export-release "Windows Desktop" "%STAGE%\Jetbrawl\Jetbrawl.exe" >"%STAGE%\export.log" 2>&1
if errorlevel 1 goto :export_failed
if not exist "%STAGE%\Jetbrawl\Jetbrawl.exe" goto :export_failed
if exist "%STAGE%\Jetbrawl\Jetbrawl.tmp" goto :export_failed
copy /y "%~dp0tools\dist_readme.txt" "%STAGE%\Jetbrawl\README.txt" >nul

if exist "%~dp0build\Jetbrawl-win64.zip" del "%~dp0build\Jetbrawl-win64.zip"
rem Windows' own tar writes a proper zip; PowerShell 5's Compress-Archive writes backslash paths.
"%SystemRoot%\System32\tar.exe" -a -cf "%~dp0build\Jetbrawl-win64.zip" -C "%STAGE%" Jetbrawl
if not exist "%~dp0build\Jetbrawl-win64.zip" (
  echo The exe was built, but zipping it failed.
  exit /b 1
)
echo.
echo Built build\Jetbrawl-win64.zip

rem Refresh the unpacked copy too, if it is not in use.
if not exist "%~dp0build\Jetbrawl" mkdir "%~dp0build\Jetbrawl"
if exist "%~dp0build\Jetbrawl\Jetbrawl.tmp" del "%~dp0build\Jetbrawl\Jetbrawl.tmp" >nul 2>&1
copy /y "%STAGE%\Jetbrawl\Jetbrawl.exe" "%~dp0build\Jetbrawl\Jetbrawl.exe" >nul 2>&1
if errorlevel 1 (
  echo build\Jetbrawl\Jetbrawl.exe is in use ^(is the game running?^), so that copy is still the old one.
  echo The zip is up to date. Close the game and run build.bat again to refresh the unpacked copy.
) else (
  copy /y "%STAGE%\Jetbrawl\README.txt" "%~dp0build\Jetbrawl\README.txt" >nul
  echo and refreshed build\Jetbrawl\Jetbrawl.exe
)
exit /b 0

:export_failed
echo The export failed. The last lines of build\stage\export.log:
powershell -NoProfile -Command "Get-Content -Tail 6 '%STAGE%\export.log'"
exit /b 1
