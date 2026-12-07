#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$REPO/dist/media}"
export THEME=doom
for tool in agg magick python3; do
  command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 2; }
done

FRAMES="$(mktemp -d)"
trap 'rm -rf "$FRAMES"' EXIT
COLS=220 ROWS=40 SHOTS="$FRAMES/after" "$REPO/tests/e2e/pane.sh"
COLS=220 ROWS=40 SHOTS="$FRAMES/before" WITH_MOD=0 "$REPO/tests/e2e/pane.sh"
COLS=160 ROWS=26 SHOTS="$FRAMES/states" "$REPO/tests/e2e/states.sh"

render() {
  local ans="$1" png="$2"
  python3 - "$ans" "$FRAMES/frame.cast" <<'PY'
import json, sys
ans, cast = sys.argv[1:]
lines = open(ans, encoding="utf-8").read().rstrip("\n").split("\n")
text = "\r\n".join(lines)
cols = int(__import__("os").environ.get("CAST_COLS", "220"))
rows = len(lines)
with open(cast, "w") as f:
    f.write(json.dumps({"version": 2, "width": cols, "height": rows}) + "\n")
    f.write(json.dumps([0.0, "o", "\x1b[H\x1b[2J" + text]) + "\n")
PY
  agg --last-frame-duration 1 --font-size 14 "$FRAMES/frame.cast" "$FRAMES/frame.gif" >/dev/null
  magick "$FRAMES/frame.gif[0]" "$png"
}

mkdir -p "$OUT"
render "$FRAMES/before/01-before.ans" "$OUT/before-sessions.png"
render "$FRAMES/before/02-palette.ans" "$OUT/before-palette.png"
render "$FRAMES/after/03-list.ans" "$OUT/after-list.png"
render "$FRAMES/after/03b-hover.ans" "$OUT/after-hover.png"
render "$FRAMES/after/04-cards-state.ans" "$OUT/after-cards.png"
render "$FRAMES/after/05-cards-repo.ans" "$OUT/after-by-repo.png"
for state in empty logged-out; do
  CAST_COLS=160 render "$FRAMES/states/$state.ans" "$OUT/state-$state.png"
done
CAST_COLS=150 render "$FRAMES/states/narrow.ans" "$OUT/state-narrow.png"
magick -delay 220 -loop 0 "$OUT/after-list.png" "$OUT/after-hover.png" "$OUT/after-cards.png" \
  "$OUT/after-by-repo.png" "$OUT/state-narrow.png" -layers Optimize "$OUT/demo.gif"
echo "wrote $OUT"
