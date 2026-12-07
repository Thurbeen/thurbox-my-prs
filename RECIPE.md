# my-prs

The open pull requests and merge requests the user authored on GitHub, GitLab
and Azure DevOps, in a side column of their own.

## What you see

A focusable pane in the `prs` slot: a column right of the agent pane that
takes 25% of the screen, between 40 and 56 columns wide. It shows a dense
list grouped under Needs you, Ready to merge, Waiting on review and Drafts.
Each row has a CI glyph, a review glyph, the repository, the number, the title
and the age. A detail strip under the list shows the selected one's branch
and URL. `F3` or the **PRs** pill shows and hides the column. The column
starts hidden. Below the layout's two-panel width (80 columns by default)
thurbox draws only the agent pane, and the column with it is not drawn.

## Interface

- Reads, through its helper `bin/my-prs` (Python 3, standard library only):
  - `gh auth status --json hosts`, then `gh api --hostname <host> graphql`
    once per logged-in GitHub host.
  - `glab auth status --all --output json`, then
    `glab api --hostname <host> graphql` once per logged-in GitLab host.
  - `az account show`, then `az rest` with the Azure DevOps resource: the
    profile, the organizations, one pull request search per organization and
    one policy call per pull request. A logged-out `az` means `az login`.
  - `git -C <path> config --get remote.origin.url` in each repository and
    session directory thurbox knows, to find a local clone for a pull request.
  - Its own last answer, `list.tsv` below, once at start, with no network.
- Reads from thurbox: `thurbox.repos`, `thurbox.sessions`, `thurbox.agents`,
  `thurbox.runs`, `thurbox.granted`, `thurbox.theme`, `thurbox.hover`,
  `thurbox.ui_dir`, `thurbox.taken_at_ms` and `store.selected`. The layout
  lines read `ctx.slots`.
- Runs: the helper, through the `run` capability: `bin/my-prs list` to fetch,
  and `bin/my-prs copy <url>` for `y`, which pipes the URL into the first of
  `wl-copy`, `xclip`, `xsel`, `pbcopy` or `clip.exe` it finds.
- Writes:
  - `list.tsv` and `azure-ids.json` (the user's Azure DevOps identity per
    organization) in `$XDG_CACHE_HOME/thurbox-my-prs/`, which is
    `~/.cache/thurbox-my-prs/` when the variable is unset.
  - The system clipboard, on `y`.
  - On `s`, through the `sessions` capability: a new session with a git
    worktree on the pull request's branch, in the user's local clone.
- Exposes:
  - The `prs` slot, filled by the lines in `layout/column.snippet`.
  - `store["panels.prs"]`: `true` when the column is shown.
  - Palette actions `myprs.toggle`, `myprs.open`, `myprs.copy`,
    `myprs.session`, `myprs.refresh`. Pane actions `myprs.next`,
    `myprs.previous`, `myprs.group`, `myprs.look`. None takes arguments.
  - Its state in `thurbox-cli ui state`, mod `myprs`:
    `{ group, look, count, selected, run }`.
  - The file `list.tsv`: one record per line, fields separated by tabs.
    - `forge`: kind (`github`, `gitlab`, `azure`), host, state (`ok`,
      `missing`, `logged-out`, `error`), login, message.
    - `pr`: kind, host, repository, number, title, URL, draft (`1`/`0`), CI
      (`pass`, `fail`, `pending`, `none`), review (`approved`, `changes`,
      `required`, `none`), conflict (`1`/`0`), created, updated, branch,
      local clone path.
    - `fetched`: the time of the answer, ISO 8601 UTC.
  - No setting and no `user.*` event.
- Keys: `F3` (global) shows or hides the column. While it is focused: `up`
  `down` `j` `k` move, `enter` or `o` opens, `y` copies the URL, `s` starts a
  session, `g` groups by state or repository, `v` switches list and cards,
  `r` refreshes.
- Mouse: hover marks a row, a click selects it, a double-click opens it, the
  wheel moves the selection, and a click on the URL in the detail strip opens
  it.

## Setup

1. Make sure `python3` is on PATH. Every fetch runs through it.
2. Back up `layout.lua` in the interface directory.
3. Add the lines from `thurbox-my-prs/layout/column.snippet` inside the
   `columns` block of `layout.lua`, after the `center` entry, indented to match
   it. They need `local panels = require("lib.panels")` at the top of the
   file and the layout function's `ctx` argument. The bundled `layout.lua` has
   both.
4. Run `thurbox-cli mod check`.
5. Ask the user which forges they use. Each one needs its CLI installed and
   logged in: `gh auth login`, `glab auth login` or `az login`. Do not log in
   for them.
6. For `y`: one of `wl-copy`, `xclip`, `xsel`, `pbcopy` or `clip.exe` on PATH.

## Integration

- This mod provides `prs`: the file `list.tsv` in
  `$XDG_CACHE_HOME/thurbox-my-prs/` (`~/.cache/thurbox-my-prs/` when unset).
  It holds the open pull requests and merge requests the user authored. It is
  not the ones waiting for the user's review. Its format is under Interface.
  It is as fresh as the last fetch, which happens only while the column is
  shown. If an installed mod accepts `prs`, tell the user it can read that
  file, and point it there only if they agree.
- This mod accepts no topic.

## Watch out

- A fetch calls the network the first time the column is shown, every 5
  minutes while it is shown, when thurbox's repositories or sessions change,
  and on `r`. Azure DevOps costs one extra call per pull request, for its
  policies.
- It runs `python3`, `gh`, `glab`, `az`, `git` and a clipboard tool on this
  machine. It never reads or prints a token: each CLI signs its own calls.
- A missing or logged-out CLI is a state in the pane, not an error.
- The column takes a quarter of the screen. On a small screen, lower `pct` or
  `max` in the lines you added to `layout.lua`.
- `F3` is a global key. `thurbox-cli mod check` names a clash with another
  mod's key.

## Remove

1. Remove the lines you added to `layout.lua`, or restore its backup.
2. Delete `$XDG_CACHE_HOME/thurbox-my-prs/` (`~/.cache/thurbox-my-prs/` when
   unset) if the user wants the cache gone.
3. If another mod was pointed at `list.tsv`, clear that setting in it.
4. Sessions and worktrees started with `s` stay. Tell the user they are theirs
   to keep or remove.

## Done when

`thurbox-cli mod check` exits 0 and loads `myprs`. `F3` shows the column
right of the agent pane, with the user's pull requests or a clear state for
each forge.
