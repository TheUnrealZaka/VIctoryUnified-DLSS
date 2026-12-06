@echo off
rem Makes every pipeline earlier runs listed before you play (all processors, the game held at its menu),
rem writes the shader and pipeline cache and closes on its own. Run once after an update; then play-5060.cmd.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\play-5060.ps1" -Precompile %*
pause
