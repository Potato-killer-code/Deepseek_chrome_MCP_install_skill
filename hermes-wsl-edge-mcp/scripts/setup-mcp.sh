#!/bin/bash
# One-click setup: Hermes (WSL) <-> Windows Edge MCP bridge.
# Run from the repo root:  ./scripts/setup-mcp.sh
# What it does:
#   1. installs the mcp python package (Hermes MCP client dependency)
#   2. installs the wrapper script into ~/.hermes/scripts/
#   3. appends mcp_servers.chrome to ~/.hermes/config.yaml (idempotent)
#   4. configures Windows portproxy + firewall rule (ONE UAC popup, click Yes)
#   5. copies start-debug-edge.bat to the Windows Startup folder (auto-start at logon)
#   6. launches the debug-enabled Edge right away
set -e
cd "$(dirname "$0")/.."

echo "==> [1/6] Installing mcp python package (Hermes MCP client)..."
python3 -m pip install mcp --break-system-packages 2>/dev/null \
  || python3 -m pip install mcp 2>/dev/null \
  || pip install mcp

echo "==> [2/6] Installing wrapper script to ~/.hermes/scripts/..."
mkdir -p ~/.hermes/scripts
cp scripts/chrome-mcp-wrapper.sh ~/.hermes/scripts/
chmod +x ~/.hermes/scripts/chrome-mcp-wrapper.sh

echo "==> [3/6] Adding mcp_servers.chrome to ~/.hermes/config.yaml..."
CFG=~/.hermes/config.yaml
if grep -q "chrome-mcp-wrapper" "$CFG" 2>/dev/null; then
  echo "    already present, skipping."
else
  cat >> "$CFG" <<EOF

mcp_servers:
  chrome:
    command: "$HOME/.hermes/scripts/chrome-mcp-wrapper.sh"
    args: []
    timeout: 180
    connect_timeout: 90
EOF
  echo "    added."
fi

echo "==> [4/6] Setting up Windows portproxy + firewall (a UAC popup will appear - click Yes)..."
GW=$(ip route show default 2>/dev/null | awk '{print $3}')
[ -z "$GW" ] && { echo "ERROR: cannot resolve WSL gateway IP" >&2; exit 1; }
SUBNET="${GW%.*}.0/20"   # WSL2 default NAT subnet is /20
CMD="netsh interface portproxy add v4tov4 listenport=9223 listenaddress=0.0.0.0 connectport=9222 connectaddress=127.0.0.1; netsh advfirewall firewall add rule name=CDP9223-WSL dir=in action=allow protocol=TCP localport=9223 remoteip=${SUBNET}"
powershell.exe -NoProfile -Command "
  \$pp = netsh interface portproxy show v4tov4 | Select-String '9223'
  \$fw = netsh advfirewall firewall show rule name=CDP9223-WSL 2>\$null | Select-String 'CDP9223-WSL'
  if (-not \$pp -or -not \$fw) {
    Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-Command','${CMD}' -Wait
  } else { Write-Output '    already configured.' }
"

echo "==> [5/6] Optional: auto-start at Windows logon..."
read -r -p "    Add debug Edge to the Windows Startup folder? (y/N) " ans
if [ "${ans,,}" = "y" ]; then
  WINUSER=$(ls /mnt/c/Users/ 2>/dev/null | grep -viE '^(public|default|all users|defaultuser0)$' | head -1)
  STARTUP="/mnt/c/Users/${WINUSER}/AppData/Roaming/Microsoft/Windows/Start Menu/Programs/Startup"
  if [ -d "$STARTUP" ]; then
    cp scripts/start-debug-edge.bat "$STARTUP/"
    echo "    copied to $STARTUP"
  else
    echo "    (startup folder not found - run scripts/start-debug-edge.bat manually after reboot)"
  fi
else
  echo "    skipped (on-demand mode: run scripts/ensure-debug-edge.sh when the agent needs the browser)"
fi

echo "==> [6/6] Launching debug-enabled Edge now..."
scripts/ensure-debug-edge.sh edge || true

echo
echo "Done. Next steps:"
echo "  1. Restart Hermes (MCP servers are read at startup)."
echo "  2. Say: '打开 https://xxx 看看' - the agent will drive your real Edge."
