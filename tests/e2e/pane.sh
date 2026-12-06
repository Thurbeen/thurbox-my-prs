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

log "the pill and F3 bring the pane forward, grouped by what each PR waits on"
wait_for 'PRs · F3' "the action band has no PRs pill"
send F3
wait_for 'My PRs' "F3 did not show the pane"
wait_for '● 3 needs you +● 2 ready +● 2 waiting +● 2 drafts' "the summary does not count each state" 150
wait_for '● github.com mock-user +● gitlab.example.com mock-user' "the forge line does not show both hosts"
wait_for 'NEEDS YOU · 3' "no needs-you card"
wait_for 'READY TO MERGE · 2' "no ready card"
wait_for 'WAITING ON REVIEW · 2' "no waiting card"
wait_for 'DRAFTS · 2' "no drafts card"
wait_for '✗ +– +acme/api +#412 +fix: retry the webhook.*CI failing +[0-9]+h' "the failing row lacks its CI glyph, reason or age"
wait_for '± changes +acme/web +#1873' "the changes-requested row has no review chip"
wait_for '✓ approved +platform/infra +#231' "the GitLab MR is not listed as approved"
wait_for 'CI failing · no review · opened [0-9]+h ago · fix-webhook-drift' "the detail strip does not describe the selection"
never 'mock@' "an address is on screen"
shot 03-cards-state

log "the mouse: hover lights a row, a click selects it, the wheel moves the selection"
point '#231'
wait_for '▎✓ +✓ approved +platform/infra +#231' "hover does not mark the row under the pointer" 50
never '▎✗ +– +acme/api +#412' "the selected row wears the hover mark"
shot 03b-hover
click '#1873'
wait_for 'changes requested · opened 2d ago · dark-billing' "a click on #1873 did not select it" 50
wheel '#1873' 65
wait_for 'merge conflict · opened [0-9]d ago · session-hook' "the wheel did not move to the next row" 50
wheel '#1869' 64
wait_for 'dark-billing' "the wheel up did not move back" 50

log "keys: j/k move, enter opens, y copies, a double-click opens"
send j
wait_for 'session-hook' "j did not move down" 50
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

log "g groups by repository, v shows the list"
send F3
sleep 0.3
send F3
wait_for 'My PRs' "the pane did not come back"
send g
wait_for 'acme/api · 2' "g did not group by repository"
wait_for 'platform/infra · 2' "no platform/infra card"
shot 04-cards-repo
send g
wait_for 'NEEDS YOU · 3' "g did not group by state again"
send v
wait_for 'CI +REVIEW +REPO +# +TITLE' "v did not show the list header"
wait_for '─ NEEDS YOU · 3 ─' "the list has no state rules"
shot 05-table
send v

log "the palette offers its actions"
send C-p
sleep 0.5
send -l "My PRs: refresh"
wait_for 'My PRs: refresh' "the palette does not offer refresh"
send Escape

log "PASS"
