#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

log "a scratch interface, a Fleet, and a clone of acme/api thurbox knows"
WS="$ROOT/src/api"
mkdir -p "$WS"
git -C "$WS" init -q -b main
git -C "$WS" remote add origin git@github.com:acme/api.git
git -C "$WS" -c user.name=demo -c user.email=demo@example.invalid commit -q --allow-empty -m init
start_thurbox
"$FLEET" apply --create-only -f - >/dev/null <<JSON
{"apiVersion":"fleet/v1alpha1","kind":"Task","metadata":{"name":"api","labels":{"thurbox.dev/name":"api"}},
 "spec":{"harness":"claude","host":"local","workspace":["file://$WS"],"dispatch":false}}
JSON
wait_for 'Sessions' "thurbox did not start" 150
sleep 1

if [ "${WITH_MOD:-1}" != 1 ]; then
  shot 01-before
  send C-p
  sleep 0.5
  send -l "PRs"
  sleep 1
  never 'My PRs' "the palette offers My PRs without the mod"
  shot 02-palette
  log "PASS (before: no PRs pane)"
  exit 0
fi

log "F3 opens a side column right of the agent pane, as a dense list grouped by what each PR waits on"
wait_for 'PRs · F3' "the action band has no PRs pill"
never 'My PRs' "the column is open before F3"
send F3
wait_for 'My PRs' "F3 did not show the pane"
wait_for 'Sessions.*[╮┓┐][┏╭┌].*My PRs' "the PRs column is not right of the sessions and agent panes"
wait_for '✗5 ✓3 ◌3 ✎3' "the summary does not count each state" 150
wait_for '● github.com mock-user' "the forge line does not show github.com"
wait_for '● gitlab.example.com mock-user' "the forge line does not show the GitLab host"
wait_for '● dev.azure.com Mock User' "the forge line does not show Azure DevOps"
wait_for ' CI +REPO +# +TITLE' "no list header"
wait_for '─ NEEDS YOU · 5 ─' "no needs-you rule"
thin_and_whole 40 56
wait_for '─ READY TO MERGE · 3 ─' "no ready rule"
wait_for '─ WAITING ON REVIEW · 3 ─' "no waiting rule"
wait_for '─ DRAFTS · 3 ─' "no drafts rule"
wait_for '▍ ✗ +– +api +#412 +fix: retry the webho.* [0-9]+h' "the failing row lacks its CI glyph or age"
wait_for '✓ ± +web +#1873' "the changes-requested row has no review glyph"
wait_for '✓ ✓ +infra +#231' "the GitLab MR is not listed as approved"
wait_for '✗ ◌ +ledger +#3107 +fix: round' "the Azure DevOps PR with a rejected policy is not listed as failing"
wait_for '✓ ± +pipelines +#55 ' "the Azure DevOps PR waiting for its author has no review glyph"
wait_for '✓ ✓ +app +#842 ' "the approved Azure DevOps PR is not ready"
wait_for 'CI failing · no review · opened [0-9]+h ago' "the detail strip does not describe the selection"
never 'mock@' "an address is on screen"
shot 03-list

log "the mouse: hover lights a row, a click selects it, the wheel moves the selection"
point '#231'
wait_for '▍▎✓ +✓ +infra +#231' "hover does not mark the row under the pointer" 50
never '▍▎✗ +– +api +#412' "the selected row wears the hover mark"
shot 03b-hover
click '#1873'
wait_for '⎇ dark-billing' "a click on #1873 did not select it" 50
wheel '#1873' 65
wait_for '⎇ session-hook' "the wheel did not move to the next row" 50
wheel '#1869' 64
wait_for '⎇ dark-billing' "the wheel up did not move back" 50

log "keys: j/k move, enter opens, y copies, a double-click opens"
send j
wait_for '⎇ session-hook' "j did not move down" 50
send k
send Enter
for _ in $(seq 50); do [ -s "$OPENED" ] && break; sleep 0.2; done
grep -qx 'https://github.com/acme/web/pull/1873' "$OPENED" || die "enter did not open #1873: $(cat "$OPENED" 2>/dev/null)"
send y
wait_for 'copied https://github.com/acme/web/pull/1873' "y did not report the copy" 75
[ "$(cat "$CLIPBOARD")" = "https://github.com/acme/web/pull/1873" ] || die "the clipboard holds '$(cat "$CLIPBOARD")'"
click '#409' 2
for _ in $(seq 50); do grep -q 'acme/api/pull/409' "$OPENED" && break; sleep 0.2; done
grep -qx 'https://github.com/acme/api/pull/409' "$OPENED" || die "a double-click did not open #409"

log "s starts a session on the PR's branch in the clone thurbox knows; elsewhere it says why not"
click '#1873'
send s
wait_for 'no local clone of acme/web' "s on a repository with no clone did not say so" 75
click '#412'
send s
for _ in $(seq 75); do "$FLEET" get task api-412 >/dev/null 2>&1 && break; sleep 0.2; done
"$FLEET" get task api-412 >"$ROOT/api-412.json" 2>&1 || die "s did not create the Task api-412: $(capture | tail -3)"
grep -q 'fix-webhook-drift' "$ROOT/api-412.json" || die "api-412 is not on the PR's branch: $(cat "$ROOT/api-412.json")"
never 'could not create' "thurbox refused the session"

log "F3 hides the column and shows it again; v shows cards, g groups them by repository"
send F3
for _ in $(seq 25); do capture | grep -q 'My PRs' || break; sleep 0.2; done
never 'My PRs' "F3 did not hide the column"
wait_for 'Sessions' "hiding the column took the sessions pane with it"
send F3
wait_for 'My PRs' "the column did not come back"
send v
wait_for '╭ NEEDS YOU · 5' "v did not show cards"
wait_for '╭ DRAFTS · 3' "no drafts card"
shot 04-cards-state
send g
wait_for 'acme/api · 2' "g did not group by repository"
wait_for 'fabrikam/Ops/pipelines · 2' "no card for the Azure DevOps repository"
shot 05-cards-repo
send g
send v
wait_for '─ NEEDS YOU · 5 ─' "v did not bring the list back"

log "the palette offers its actions"
send C-p
sleep 0.5
send -l "My PRs: refresh"
wait_for 'My PRs: refresh' "the palette does not offer refresh"
send Escape

log "PASS"
