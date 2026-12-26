@echo off
rem PC skeleton launcher: use pwsh if present, else powershell.
rem -SelfTest runs in foreground (you need to see output); other args run hidden.
setlocal
set "PSEXE=pwsh.exe"
where pwsh.exe >nul 2>nul || set "PSEXE=powershell.exe"
set "APP=%~dp0src\App.ps1"
if not exist "%APP%" (
  echo [FAIL] missing entry: %APP%
  exit /b 1
)
if /i "%~1"=="-SelfTest" (
  "%PSEXE%" -NoProfile -ExecutionPolicy Bypass -File "%APP%" %*
  exit /b %ERRORLEVEL%
)
start "" "%PSEXE%" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%APP%" %*
exit /b 0
