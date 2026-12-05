@echo off
rem Asks again where the shader cache goes. Close the game first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" -ChooseCache
pause
