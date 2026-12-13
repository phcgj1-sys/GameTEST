@echo off
setlocal
rem PC-bang game check - runs pc-check.ps1 next to this file (no install, no admin needed)
rem Optional: pc-check.bat -Seat 23 -Share \\SERVER\pcbang   (or put share=... in pc-check.config)
title PC check
rem Console window: hidden only when this console exists just for the bat.
rem  Double-click: the command line ends with  " "  so it is hidden at once.
rem  Other cmd /c starts (shortcut with arguments, Run as administrator, PowerShell window): the script hides it
rem  itself, but only when no other program (such as the user's own PowerShell window) shares this console.
set "PCB_HIDE="
set "PCB_MAYHIDE="
set "PCB_CL=%cmdcmdline:"=#%"
if "%PCB_CL:~-3%"=="# #" set "PCB_HIDE=-WindowStyle Hidden"
if not defined PCB_HIDE if /i not "%PCB_CL: /c =%"=="%PCB_CL%" set "PCB_MAYHIDE=1"
set "PCB_CL="
rem Run the ps1 with the same name as this bat (a re-downloaded "pc-check (1).bat" runs "pc-check (1).ps1")
set "PCB_PS1=%~dpn0.ps1"
if not exist "%PCB_PS1%" set "PCB_PS1=%~dp0pc-check.ps1"
if not exist "%PCB_PS1%" goto noscript
rem Only the program windows are shown: the console stays hidden (it comes back by itself with -NoGui or if windows cannot open)
set "PCB_BAT=1"
powershell -NoProfile -ExecutionPolicy Bypass %PCB_HIDE% -File "%PCB_PS1%" %*
if errorlevel 1 start "PC check" cmd /k "echo pc-check.ps1 stopped with an error. To see why, open a command prompt in this folder and run: pc-check.bat -NoGui"
exit /b 0
:noscript
echo pc-check.ps1 not found. Put pc-check.bat and pc-check.ps1 in the same folder, and extract ALL files if they came in a zip.
pause
exit /b 1
