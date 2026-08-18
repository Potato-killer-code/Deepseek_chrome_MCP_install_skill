#!/bin/bash
# Ensure the debug-enabled Edge/Chrome is running and its CDP port is reachable from WSL.
#
# Port scheme:
#   - Edge listens on 127.0.0.1:EDGE_PORT (default 9222). Windows netsh portproxy
#     forwards 0.0.0.0:PROXY_PORT (default 9223) -> 127.0.0.1:9222. WSL talks to
#     <WSL-gateway-IP>:PROXY_PORT. (Do NOT put the proxy on EDGE_PORT itself:
#     Windows then blocks Edge's 127.0.0.1 bind -> debug server silently dies.)
#   - If the browser is running WITHOUT the debug port: kills it (session restores
#     on relaunch) and starts it with the debug flags.
#
# Usage: ./ensure-debug-edge.sh [edge|chrome] [edge_port]
# Env overrides: CDP_PORT (proxy port, default 9223)
set -u
BROWSER="${1:-edge}"
PORT="${2:-9222}"            # Edge's own debug port
PROXY_PORT="${CDP_PORT:-9223}"  # WSL-reachable forwarded port

GW=$(ip route show default 2>/dev/null | awk '{print $3}')
[ -z "$GW" ] && { echo "ERROR: cannot resolve WSL gateway IP" >&2; exit 1; }
is_up() { curl -s --max-time 3 "http://${GW}:${PROXY_PORT}/json/version" >/dev/null 2>&1; }

if is_up; then
  echo "[ok] debug port ${PROXY_PORT} already reachable via ${GW}"
  exit 0
fi

# ---- locate browser + profile -------------------------------------------------
if [ "$BROWSER" = "chrome" ]; then
  if [ -f "/mnt/c/Program Files/Google/Chrome/Application/chrome.exe" ]; then
    EXE='C:\Program Files\Google\Chrome\Application\chrome.exe'
  else
    EXE='C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
  fi
  DATA_DIR='Google\Chrome\User Data'
  PROC=chrome
else
  if [ -f "/mnt/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe" ]; then
    EXE='C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
  else
    EXE='C:\Program Files\Microsoft\Edge\Application\msedge.exe'
  fi
  DATA_DIR='Microsoft\Edge\User Data'
  PROC=msedge
fi

# ---- kill a running instance that lacks the debug port ------------------------
N=$(powershell.exe -NoProfile -Command "(Get-Process ${PROC} -ErrorAction SilentlyContinue).Count" 2>/dev/null | tr -d '\r')
if [ "${N:-0}" -gt 0 ] 2>/dev/null; then
  echo "[warn] ${PROC} is running without the debug port -> restarting it (tabs are restored on relaunch)"
  cmd.exe /c "taskkill /F /IM ${PROC}.exe /T" >/dev/null 2>&1
  # wait until all processes are gone (startup boost can respawn them)
  for _ in $(seq 1 15); do
    N=$(powershell.exe -NoProfile -Command "(Get-Process ${PROC} -ErrorAction SilentlyContinue).Count" 2>/dev/null | tr -d '\r')
    [ "${N:-0}" = "0" ] && break
    sleep 1
  done
  sleep 2
fi

# ---- resolve the 8.3 short path of the real profile dir -----------------------
# Chromium 144+ ignores --remote-debugging-port when launched with the default
# profile path; a different spelling of the same directory (short name) passes
# the check while keeping the exact same profile, cookies and logins.
SHORT=$(powershell.exe -NoProfile -Command "\$fso = New-Object -ComObject Scripting.FileSystemObject; \$fso.GetFolder(\"\$env:LOCALAPPDATA\\${DATA_DIR}\").ShortPath" 2>/dev/null | tr -d '\r')
[ -z "$SHORT" ] && { echo "ERROR: cannot resolve short path for ${DATA_DIR}" >&2; exit 1; }
echo "[ok] profile short path: ${SHORT}"

# ---- launch (full interpolated arg form; NO PowerShell string concat) ---------
powershell.exe -NoProfile -Command "Start-Process -FilePath \"${EXE}\" -ArgumentList ('--remote-debugging-port=${PORT}','--user-data-dir=${SHORT}','--no-first-run','--disable-background-mode','--restore-last-session')" 2>/dev/null

for _ in $(seq 1 30); do
  sleep 2
  if is_up; then
    echo "[ok] debug port ${PROXY_PORT} is up"
    exit 0
  fi
done
echo "ERROR: port ${PROXY_PORT} not reachable after 60s (check portproxy + firewall rule CDP${PROXY_PORT}-WSL)" >&2
exit 1
