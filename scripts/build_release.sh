#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_BIN="${GODOT_BIN:-/home/kyle/.local/bin/godot}"
PRESET="${1:-Linux Public Release}"
OUT_PATH="${2:-$PROJECT_DIR/builds/linux/blindspot.x86_64}"

mkdir -p "$(dirname "$OUT_PATH")"

BACKUP_FILE="$(mktemp)"
cp "$PROJECT_DIR/project.godot" "$BACKUP_FILE"
cleanup() {
    mv -f "$BACKUP_FILE" "$PROJECT_DIR/project.godot"
}
trap cleanup EXIT

# Strip local dev-only MCP bridge autoload/plugin before export so the release binary boots with 0 errors
python3 - "$PROJECT_DIR/project.godot" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
txt = p.read_text()
txt = re.sub(r'^GodotAntigravityRuntime=.*\n', '', txt, flags=re.MULTILINE)
txt = re.sub(r'^enabled=PackedStringArray\("res://addons/[^"]*godot_antigravity_mcp[^"]*"\)\n', 'enabled=PackedStringArray()\n', txt, flags=re.MULTILINE)
txt = txt.replace('config/name="step_sister"', 'config/name="Blindspot"')
p.write_text(txt)
PY

"$GODOT_BIN" --headless --path "$PROJECT_DIR" --export-release "$PRESET" "$OUT_PATH"
chmod +x "$OUT_PATH" 2>/dev/null || true
ls -lh "$OUT_PATH"
