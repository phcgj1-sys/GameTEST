@echo off
setlocal
rem PC-bang game check - runs pc-check.ps1 next to this file (no install, no admin needed)
rem Optional: pc-check.bat -Seat 23 -Share \\SERVER\pcbang   (or put share=... in pc-check.config)
title PC check
rem Hide the console only when the bat was double-clicked (cmd /c), not when run from an open command prompt
set "PCB_HIDE="
set "PCB_CL=%cmdcmdline%"
set "PCB_CL=%PCB_CL:"=%"
if /i not "%PCB_CL: /c =%"=="%PCB_CL%" set "PCB_HIDE=-WindowStyle Hidden"
if not exist "%~dp0pc-check.ps1" (echo pc-check.ps1 not found. Put pc-check.bat and pc-check.ps1 in the same folder, and extract ALL files if they came in a zip. & pause & exit /b 1)
rem Only the program windows are shown: the console stays hidden (it comes back by itself with -NoGui or if windows cannot open)
set "PCB_BAT=1"
powershell -NoProfile -ExecutionPolicy Bypass %PCB_HIDE% -File "%~dp0pc-check.ps1" %*
if errorlevel 1 start "PC check" cmd /k "echo pc-check.ps1 stopped with an error. Run pc-check.bat -NoGui to see the message."
exit /b 0
