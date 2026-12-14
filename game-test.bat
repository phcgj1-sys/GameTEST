@echo off
setlocal
rem PC-bang real game test: records FPS (PresentMon), CPU/GPU load, GPU temp and ping while you play.
rem Usage: game-test.bat   or   game-test.bat -Seconds 120 -Seat 23 -Share \\SERVER\pcbang   or   game-test.bat -UntilStop
rem Diagnostic log (steps and per-second values, for when the game or this program freezes): %TEMP%\pcbang-game-test-log.txt
rem With a share folder (-Share or share= in pc-check.config) a copy is also written there every 10 seconds
rem Works from a local folder, a \\SERVER\share path, or a mapped drive (Z:): the admin window cannot see
rem drive letters mapped by the user, so the mapped path is turned into its \\SERVER\share form before elevating.
title PC game test
rem Console window: hidden only when this console exists just for the bat.
rem  Double-click: the command line ends with  " "  so it is hidden at once.
rem  Other cmd /c starts (shortcut with arguments, Run as administrator, PowerShell window): the script hides it
rem  itself, but only when no other program (such as the user's own PowerShell window) shares this console.
set "PCB_HIDE="
set "PCB_MAYHIDE="
set "PCB_CL=%cmdcmdline:"=#%"
if "%PCB_CL:~-3%"=="# #" set "PCB_HIDE=-WindowStyle Hidden"
if /i "%~1"=="-PcbElevated" set "PCB_HIDE=-WindowStyle Hidden"
if not defined PCB_HIDE if /i not "%PCB_CL: /c =%"=="%PCB_CL%" set "PCB_MAYHIDE=1"
set "PCB_CL="
rem Run the ps1 with the same name as this bat (a re-downloaded "game-test (1).bat" runs "game-test (1).ps1")
set "PCB_PS1=%~dpn0.ps1"
if not exist "%PCB_PS1%" set "PCB_PS1=%~dp0game-test.ps1"
if not exist "%PCB_PS1%" goto noscript
set "PCB_SELF=%~f0"
set "PCB_ARGS=%*"
fltmc >nul 2>&1
if not errorlevel 1 goto run
rem Already relaunched once (UAC off with a standard account, or fltmc blocked): run without admin, never loop
if /i "%~1"=="-PcbElevated" goto run
echo Requesting administrator rights for FPS capture...
rem cmd /d /s /c with the path in its own quotes keeps the path intact even with brackets, ampersands or carets in folder names.
rem If the admin copy fails at once (for example the share path is not reachable as admin), carry on here without admin.
powershell -NoProfile %PCB_HIDE% -Command "$f=$env:PCB_SELF; try{$r=(Get-PSDrive -Name $f.Substring(0,1) -PSProvider FileSystem -ErrorAction Stop).DisplayRoot; if($r -like '\\*'){$f=$r.TrimEnd('\')+$f.Substring(2)}}catch{}; $q=[char]34; $p=Start-Process -FilePath $env:ComSpec -Verb RunAs -WindowStyle Hidden -WorkingDirectory $env:SystemRoot -PassThru -ErrorAction Stop -ArgumentList ('/d /s /c '+$q+$q+$f+$q+' -PcbElevated '+$env:PCB_ARGS+$q); try{if($p.WaitForExit(3000) -and $p.ExitCode -ne 0){exit 3}}catch{}" >nul 2>&1
if not errorlevel 1 exit /b 0
echo Admin rights refused: continuing without FPS capture.
:run
rem Only the program windows are shown: the console stays hidden (it comes back by itself with -NoGui or if windows cannot open)
set "PCB_BAT=1"
powershell -NoProfile -ExecutionPolicy Bypass %PCB_HIDE% -File "%PCB_PS1%" %*
if errorlevel 1 start "PC game test" cmd /k "echo game-test.ps1 stopped with an error. To see why, open a command prompt in this folder and run: game-test.bat -NoGui - the end of the log file pcbang-game-test-log.txt in the TEMP folder may show where it stopped"
exit /b 0
:noscript
if /i "%~1"=="-PcbElevated" exit /b 1
echo game-test.ps1 not found. Put game-test.bat and game-test.ps1 in the same folder, and extract ALL files if they came in a zip.
pause
exit /b 1
