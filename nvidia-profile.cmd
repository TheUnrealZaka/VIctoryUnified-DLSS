@echo off
rem Asks for administrator rights, then makes the NVIDIA profile. Add -Remove to undo.
net session >nul 2>&1
if errorlevel 1 (
  if "%~1"=="" (powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs") else (powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs")
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\nvidia-profile.ps1" %*
pause
