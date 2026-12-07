#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() {
  printf '\033[1;31mFAIL:\033[0m %s\n' "$*" >&2
  if [ -n "${SCREEN:-}" ]; then
    printf '%s\n' '--- last frame ---' >&2
    capture >&2 || true
  fi
  exit 1
}

bin() {
  local dir="$1" name="$2"
  if [ -n "$dir" ]; then echo "$dir/$name"; else command -v "$name"; fi
}

THURBOX="$(bin "${THURBOX_BIN:-}" thurbox)" || die "thurbox not found"
THURBOX_CLI="$(bin "${THURBOX_BIN:-}" thurbox-cli)" || die "thurbox-cli not found"
FLEET="$(bin "${FLEET_BIN:-}" fleet)" || die "fleet not found"
RUNTIME_MUX="$(bin "${FLEET_BIN:-}" runtime-mux)" || die "runtime-mux not found"
for tool in tmux python3 git; do command -v "$tool" >/dev/null || die "$tool not found"; done

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/my-prs-e2e.XXXXXX")"
export HOME="$ROOT/home" XDG_CONFIG_HOME="$ROOT/home/.config" XDG_DATA_HOME="$ROOT/home/.local/share"
export XDG_STATE_HOME="$ROOT/home/.local/state" XDG_CACHE_HOME="$ROOT/home/.cache"
export TMUX_TMPDIR="$ROOT/tmux" THURBOX_SOCKET="my-prs-e2e"
unset THURBOX_CONFIG_DIR THURBOX_DATA_DIR THURBOX_UI_DIR FLEET_CONFIG TMUX
unset FLEET_SIGNAL_FILE FLEET_EVENT_FILE FLEET_HARNESS FLEET_HARNESS_DIR FLEET_ASSET_DIR
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$TMUX_TMPDIR"

FAKES="$ROOT/fakes"
export FAKE_FORGE="$ROOT/forge" OPENED="$ROOT/opened" CLIPBOARD="$ROOT/clipboard"
mkdir -p "$FAKES"
cp "$HERE"/tests/fakes/gh "$HERE"/tests/fakes/glab "$HERE"/tests/fakes/az "$FAKES"/
printf '#!/bin/sh\nprintf "%%s\\n" "$1" >> "%s"\n' "$OPENED" >"$FAKES/xdg-open"
printf '#!/bin/sh\ncat > "%s"\n' "$CLIPBOARD" >"$FAKES/wl-copy"
cp "$FAKES/xdg-open" "$FAKES/open"
chmod +x "$FAKES"/*
ln -s "$FLEET" "$FAKES/fleet"
ln -s "$RUNTIME_MUX" "$FAKES/runtime-mux"
for cli in ${MISSING:-}; do rm -f "$FAKES/$cli"; done
TOOLS="$ROOT/tools"
mkdir -p "$TOOLS"
IFS=: read -ra DIRS <<<"$PATH"
for dir in "${DIRS[@]}"; do
  for tool in "$dir"/*; do
    name="${tool##*/}"
    case "$name" in gh | glab | az | xdg-open | open | wl-copy | xclip | xsel | pbcopy) continue ;; esac
    [ -x "$tool" ] && [ ! -e "$TOOLS/$name" ] && ln -s "$tool" "$TOOLS/$name"
  done
done
export PATH="$FAKES:$TOOLS"
python3 "$HERE/tests/mock.py" "$FAKE_FORGE" "${SCENARIO:-full}"
SCREEN=""

stop_all() {
  [ -n "${UP_PID:-}" ] && kill "$UP_PID" >/dev/null 2>&1 || true
  [ -n "$SCREEN" ] && tmux -L "$SCREEN" kill-server >/dev/null 2>&1 || true
  tmux -L "$THURBOX_SOCKET" kill-server >/dev/null 2>&1 || true
  for sock in "$TMUX_TMPDIR"/tmux-*/*; do
    [ -S "$sock" ] && tmux -S "$sock" kill-server >/dev/null 2>&1 || true
  done
  [ -n "${UP_PID:-}" ] && wait "$UP_PID" 2>/dev/null || true
  if [ -n "${KEEP:-}" ]; then echo "sandbox kept at $ROOT"; else rm -rf "$ROOT"; fi
}
trap stop_all EXIT INT TERM

capture() { tmux -L "$SCREEN" capture-pane -p -t tbx; }
send() { tmux -L "$SCREEN" send-keys -t tbx "$@"; }
shot() {
  [ -n "${SHOTS:-}" ] || return 0
  mkdir -p "$SHOTS"
  tmux -L "$SCREEN" capture-pane -e -p -t tbx >"$SHOTS/$1.ans"
}
wait_for() {
  local pattern="$1" what="$2" tries="${3:-75}"
  for _ in $(seq "$tries"); do
    if capture | grep -Eq -- "$pattern"; then return 0; fi
    sleep 0.2
  done
  die "$what"
}
thin_and_whole() {
  capture | python3 -c '
import re, sys
lo, hi = int(sys.argv[1]), int(sys.argv[2])
lines = sys.stdin.read().split("\n")
top = next((l for l in lines if "My PRs" in l), None)
if top is None:
    sys.exit("no My PRs column")
left = max(top.rfind(c, 0, top.index("My PRs")) for c in "┏╭┌")
right = max(top.rfind(c) for c in "┓╮┐")
width = right - left + 1
if not lo <= width <= hi:
    sys.exit(f"the column is {width} wide, not {lo} to {hi}")
rows = [l[left + 1:right] for l in lines if l[left + 1:right].startswith("▍")]
if not rows:
    sys.exit("no rows")
for row in rows:
    if not re.search(r"[✓✗◌·] .*\b\d+(m|h|d|w|mo|y) *$", row):
        sys.exit(f"a row lost its glyph or its age: [{row}]")
' "$1" "$2" || die "the column is not thin with whole rows"
}
never() { if capture | grep -Eq -- "$1"; then die "$2"; fi; }
at() {
  capture | python3 -c '
import re, sys
for y, line in enumerate(sys.stdin.read().split("\n"), start=1):
    m = re.search(sys.argv[1], line)
    if m:
        print(m.start() + 1, y)
        break
' "$1"
}
click() {
  local spot x y events=""
  spot="$(at "$1")"
  [ -n "$spot" ] || die "nothing on screen matches '$1' to click"
  read -r x y <<<"$spot"
  for _ in $(seq "${2:-1}"); do events="$events"$'\e'"[<0;$x;${y}M"$'\e'"[<0;$x;${y}m"; done
  send -l "$events"
}
point() {
  local spot x y
  spot="$(at "$1")"
  [ -n "$spot" ] || die "nothing on screen matches '$1' to point at"
  read -r x y <<<"$spot"
  send -l $'\e'"[<35;$x;${y}M"
}
wheel() {
  local spot x y
  spot="$(at "$1")"
  [ -n "$spot" ] || die "nothing on screen matches '$1' to scroll over"
  read -r x y <<<"$spot"
  send -l $'\e'"[<$2;$x;${y}M"
}

add_column() {
  python3 - "$1" "$HERE/layout/column.snippet" <<'PY'
import sys
path, snippet = sys.argv[1:]
text = open(path).read()
anchor = '    children[#children + 1] = { axis = "horizontal", children = columns }'
if anchor not in text:
    sys.exit("no columns row in " + path)
block = "".join("    " + line if line.strip() else line for line in open(snippet).read().splitlines(True))
open(path, "w").write(text.replace(anchor, block + anchor, 1))
PY
}

start_thurbox() {
  "$FLEET" init >/dev/null
  export FLEET_CONFIG="$XDG_CONFIG_HOME/fleet/config.toml"
  "$FLEET" up >"$ROOT/up.log" 2>&1 &
  UP_PID=$!
  UI_DIR="$("$THURBOX_CLI" mod dir --text | sed -n 1p)"
  case "$UI_DIR" in "$ROOT"/*) ;; *) die "interface '$UI_DIR' is outside the sandbox" ;; esac
  "$THURBOX_CLI" mod new seed >/dev/null
  rm -f "$UI_DIR"/mods/*_seed.lua
  if [ "${WITH_MOD:-1}" = 1 ]; then
    ln -sfn "$HERE" "$UI_DIR/thurbox-my-prs"
    printf '\n[[mod]]\nsrc = "git+file://%s"\nfile = "thurbox-my-prs/plugins/60_my_prs.lua"\n' "$HERE" >>"$UI_DIR/mods.toml"
    add_column "$UI_DIR/layout.lua"
    "$THURBOX_CLI" mod check --text >"$ROOT/check.txt" 2>&1 || die "mod check failed: $(cat "$ROOT/check.txt")"
    grep -q 'myprs' "$ROOT/check.txt" || die "mod check did not load the pane: $(cat "$ROOT/check.txt")"
  fi
  if [ -n "${THEME:-}" ]; then
    mkdir -p "$XDG_CONFIG_HOME/thurbox"
    printf '{"theme": "%s"}\n' "$THEME" >"$XDG_CONFIG_HOME/thurbox/interface.json"
  fi
  SCREEN="my-prs-pane"
  tmux -L "$SCREEN" new-session -d -s tbx -x "${COLS:-220}" -y "${ROWS:-40}" \
    "env -u DISPLAY -u WAYLAND_DISPLAY BROWSER='$FAKES/xdg-open' PATH='$PATH' FLEET_CONFIG='$FLEET_CONFIG' FAKE_FORGE='$FAKE_FORGE' '$THURBOX'"
}
