#!/usr/bin/env bash
# Throttled cron launcher for TaskPilot watcher on Linux/Raspberry Pi.
# Used by the cron entry for intervals that a plain cron expression cannot express (e.g. 25 min).
# Usage: TaskPilot-Watch-Linux.sh <Root> <EveryMinutes> <Tag>
set -u
ROOT="${1:-}"
EVERY="${2:-30}"
TAG="${3:-TaskPilot-Watch}"
if [ -z "$ROOT" ]; then echo "usage: $0 <Root> <EveryMinutes> <Tag>" >&2; exit 2; fi
case "$EVERY" in (*[!0-9]*|'') EVERY=30;; esac
if [ "$EVERY" -lt 1 ]; then EVERY=30; fi

find_pwsh() {
  if [ -n "${TASKPILOT_PWSH:-}" ] && [ -x "$TASKPILOT_PWSH" ]; then echo "$TASKPILOT_PWSH"; return 0; fi
  if [ -x "$ROOT/System/Software/pwsh/pwsh" ]; then echo "$ROOT/System/Software/pwsh/pwsh"; return 0; fi
  if command -v pwsh >/dev/null 2>&1; then command -v pwsh; return 0; fi
  return 1
}
PWSH_BIN="$(find_pwsh)" || { echo "TaskPilot-Watch-Linux: pwsh not found" >&2; exit 1; }

STAMP_DIR="$ROOT/System/state"
mkdir -p "$STAMP_DIR" "$ROOT/System/logs"
STAMP="$STAMP_DIR/cron-watch-last-$TAG"
NOW="$(date +%s)"
LAST="$(cat "$STAMP" 2>/dev/null || echo 0)"
case "$LAST" in (*[!0-9]*|'') LAST=0;; esac
INTERVAL=$((EVERY * 60))
if [ "$LAST" -gt 0 ] && [ $((NOW - LAST)) -lt $((INTERVAL - 15)) ]; then
  exit 0
fi
printf '%s\n' "$NOW" > "$STAMP"
exec "$PWSH_BIN" -NoProfile -File "$ROOT/System/scripts/TaskPilot-Watch.ps1" -Root "$ROOT" -Once -NoOpen
