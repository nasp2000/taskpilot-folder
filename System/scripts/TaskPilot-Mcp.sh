#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$DIR/../.." && pwd)"
PWSH="${TASKPILOT_PWSH:-}"
if [ -z "$PWSH" ] || [ ! -x "$PWSH" ]; then
  if [ -x "$HOME/.local/share/taskpilot-pwsh/pwsh" ]; then PWSH="$HOME/.local/share/taskpilot-pwsh/pwsh"; else PWSH="$(command -v pwsh)"; fi
fi
exec "$PWSH" -NoProfile -File "$DIR/TaskPilot-Mcp.ps1" -Root "$ROOT" -Mcp "$@"
