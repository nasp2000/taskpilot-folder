#!/usr/bin/env bash
# TaskPilot-Linux.sh - root launcher for Linux / Raspberry Pi: starts the local bridge and opens the board.
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)"
exec bash "$ROOT/System/scripts/TaskPilot.sh" "$@"
