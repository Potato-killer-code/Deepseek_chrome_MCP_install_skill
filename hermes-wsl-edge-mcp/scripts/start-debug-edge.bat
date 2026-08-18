@echo off
rem ============================================================
rem  Start debug-enabled Edge (CDP port 9222) on the real profile
rem  Bypasses Chromium 144+ which ignores --remote-debugging-port
rem  when launched with the default profile path: we pass the
rem  8.3 short name of the SAME directory (cookies/logins intact).
rem  Short path is resolved dynamically, so this works on any machine.
rem ============================================================
setlocal
set "EDGE=%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"
if not exist "%EDGE%" set "EDGE=%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"
if not exist "%EDGE%" (
  echo Edge not found. Install Microsoft Edge or edit this script.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$fso = New-Object -ComObject Scripting.FileSystemObject;" ^
  "$short = $fso.GetFolder($env:LOCALAPPDATA + '\Microsoft\Edge\User Data').ShortPath;" ^
  "Start-Process -FilePath \"%EDGE%\" -ArgumentList ('--remote-debugging-port=9222','--user-data-dir=' + $short,'--no-first-run')"
endlocal
