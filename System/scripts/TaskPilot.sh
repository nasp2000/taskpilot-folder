#!/usr/bin/env bash
# TaskPilot launcher for Linux / Raspberry Pi: starts the hidden local bridge and opens System/index.html.
# Requirements: PowerShell 7 (pwsh in PATH, TASKPILOT_PWSH=/path/to/pwsh, or portable System/Software/pwsh/pwsh).
# Extra arguments are passed to TaskPilot-Bridge.ps1 (e.g. -NoBrowser, -Port 47800).
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
find_pwsh() {
  if [ -n "${TASKPILOT_PWSH:-}" ] && [ -x "$TASKPILOT_PWSH" ]; then echo "$TASKPILOT_PWSH"; return 0; fi
  if [ -x "$ROOT/System/Software/pwsh/pwsh" ]; then echo "$ROOT/System/Software/pwsh/pwsh"; return 0; fi
  if command -v pwsh >/dev/null 2>&1; then command -v pwsh; return 0; fi
  return 1
}
PWSH_BIN="$(find_pwsh)" || { echo "TaskPilot: PowerShell 7 (pwsh) not found. Install it or set TASKPILOT_PWSH." >&2; exit 1; }
mkdir -p "$ROOT/System/logs"
LOG="$ROOT/System/logs/bridge.log"
# Detach the bridge from the terminal; TaskPilot-Bridge.ps1 opens the browser itself when it starts.
nohup "$PWSH_BIN" -NoProfile -File "$ROOT/System/scripts/TaskPilot-Bridge.ps1" -Root "$ROOT" "$@" >> "$LOG" 2>&1 &
disown 2>/dev/null || true
echo "TaskPilot bridge starting (log: $LOG)"
