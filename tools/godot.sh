#!/usr/bin/env bash
# Runs the Godot console build against this project, wherever winget put it.
#   tools/godot.sh --headless --import
#   tools/godot.sh --headless -s res://tests/run_tests.gd
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
exe="${GODOT:-}"
if [ -z "$exe" ]; then
  exe="$(find "$LOCALAPPDATA/Microsoft/WinGet/Packages" -maxdepth 2 -iname 'Godot_v*_console.exe' 2>/dev/null | sort | tail -1)"
fi
if [ -z "$exe" ]; then
  echo "Godot not found. Install it (winget install GodotEngine.GodotEngine) or set GODOT=/path/to/godot_console.exe" >&2
  exit 127
fi
exec "$exe" --path "$here" "$@"
