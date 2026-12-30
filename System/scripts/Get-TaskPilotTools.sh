#!/usr/bin/env bash
# TaskPilot portable tool downloader for Linux / Raspberry Pi (PowerShell 7).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
find_pwsh() {
  if [ -n "${TASKPILOT_PWSH:-}" ] && [ -x "$TASKPILOT_PWSH" ]; then echo "$TASKPILOT_PWSH"; return 0; fi
  if [ -x "$ROOT/System/Software/pwsh/pwsh" ]; then echo "$ROOT/System/Software/pwsh/pwsh"; return 0; fi
  if command -v pwsh >/dev/null 2>&1; then command -v pwsh; return 0; fi
  return 1
}
PWSH_BIN="$(find_pwsh)" || { echo "Get-TaskPilotTools: PowerShell 7 (pwsh) not found. Install it or set TASKPILOT_PWSH." >&2; exit 1; }
exec "$PWSH_BIN" -NoProfile -File "$HERE/Get-TaskPilotTools.ps1" "$@"
