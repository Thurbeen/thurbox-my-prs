#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

state() {
  local name="$1"
  shift
  env "$@" bash -c '
    set -euo pipefail
    source "$0/lib.sh"
    start_thurbox
    wait_for "Help · F1|F1" "thurbox did not start" 150
    sleep 1
    send F3
    wait_for "My PRs" "F3 did not show the pane"
    case "$1" in
      empty)
        wait_for "✓  No open pull requests or merge requests" "no empty state" 150
        wait_for "Anything you open on a logged-in host shows here" "the empty state does not say what fills it"
        ;;
      logged-out)
        wait_for "○ GitHub · gh not installed" "a missing gh is not a clear state" 150
        wait_for "○ gitlab.example.com · logged out: glab auth login" "a logged-out glab is not a clear state"
        never "✗ gitlab|failed" "a logged-out forge reads as an error"
        ;;
      narrow)
        wait_for "✗3 ✓2 ◌2 ✎2" "the narrow summary is not compact" 150
        wait_for "─ NEEDS YOU · 3 ─" "the narrow list has no state rules"
        wait_for "✗ – +api +#412 +fix: retry" "the narrow row lost its glyphs, repository or title"
        never "± changes" "the narrow row still spells the review chip"
        wait_for "Sessions.*[╮┓┐][┏╭┌].*My PRs" "the narrow column is not beside the agent pane"
        ;;
    esac
    shot "$1"
    log "PASS ($1)"
  ' "$HERE" "$name"
}

[ -n "${ONLY:-}" ] || state empty SCENARIO=empty
[ -n "${ONLY:-}" ] || state logged-out SCENARIO=glab-logged-out MISSING=gh
state narrow COLS=150 ROWS=30
