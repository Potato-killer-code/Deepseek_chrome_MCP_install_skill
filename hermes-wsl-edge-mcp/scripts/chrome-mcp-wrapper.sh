#!/bin/bash
# chrome-devtools-mcp wrapper for WSL.
# Resolves the Windows host (WSL gateway) IP at runtime so the MCP config
# survives WSL2 IP changes across restarts.
#
# Usage in ~/.hermes/config.yaml:
#   mcp_servers:
#     chrome:
#       command: "/path/to/chrome-mcp-wrapper.sh"
#       args: []
#       timeout: 180
#       connect_timeout: 90
#
# Env overrides: CDP_PORT (default 9222)
set -u
GW=$(ip route show default 2>/dev/null | awk '{print $3}')
PORT="${CDP_PORT:-9223}"
if [ -z "$GW" ]; then
  echo "ERROR: cannot resolve WSL gateway IP (ip route show default)" >&2
  exit 1
fi
exec npx -y chrome-devtools-mcp@latest --browserUrl "http://${GW}:${PORT}" \
  --no-usage-statistics --no-performance-crux --screenshotFormat jpeg "$@"
