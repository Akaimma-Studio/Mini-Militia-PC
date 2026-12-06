@echo off
rem Builds the Android version: build\Jetbrawl.apk, to copy to a phone and install.
rem Needs: Godot's Android export template (android_release.apk in %APPDATA%\Godot\export_templates\<version>),
rem Java 17, and the Android SDK, with their paths set in Godot's editor settings (Java SDK Path,
rem Android SDK Path). See README.md, "Android".
rem The APK is signed with this PC's Android debug key (%USERPROFILE%\.android\debug.keystore), which
rem is fine for installing it yourself. A copy built on another PC is signed differently, and a phone
rem will only update the app in place from an APK with the same signature.
setlocal
set "GODOT_EXE="
for /f "delims=" %%G in ('dir /b /s "%LOCALAPPDATA%\Microsoft\WinGet\Packages\Godot_v*_console.exe" 2^>nul') do set "GODOT_EXE=%%G"
if not defined GODOT_EXE for /f "delims=" %%G in ('where godot_console 2^>nul') do if not defined GODOT_EXE set "GODOT_EXE=%%G"
if not defined GODOT_EXE (
  echo Godot 4 was not found. Install it with:  winget install GodotEngine.GodotEngine
  exit /b 1
)
set "KEY=%USERPROFILE%\.android\debug.keystore"
if not exist "%KEY%" (
  echo No Android debug key at %KEY%. Make one with:
  echo   keytool -genkeypair -v -keystore "%KEY%" -storepass android -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
  exit /b 1
)
set "GODOT_ANDROID_KEYSTORE_RELEASE_PATH=%KEY%"
set "GODOT_ANDROID_KEYSTORE_RELEASE_USER=androiddebugkey"
set "GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=android"
if not exist "%~dp0build" mkdir "%~dp0build"
if exist "%~dp0build\Jetbrawl.apk" del "%~dp0build\Jetbrawl.apk"
"%GODOT_EXE%" --headless --path "%~dp0." --import >nul 2>&1
"%GODOT_EXE%" --headless --path "%~dp0." --export-release "Android" "%~dp0build\Jetbrawl.apk" >"%~dp0build\android_export.log" 2>&1
if not exist "%~dp0build\Jetbrawl.apk" (
  echo The Android export failed. The last lines of build\android_export.log:
  powershell -NoProfile -Command "Get-Content -Tail 8 '%~dp0build\android_export.log'"
  exit /b 1
)
echo.
echo Built build\Jetbrawl.apk
