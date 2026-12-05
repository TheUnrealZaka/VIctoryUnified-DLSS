@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\configure.ps1" %*
if errorlevel 1 goto end
rem Then asks where the shader cache goes (change-cache.cmd asks again).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" -ChooseCache
:end
pause
