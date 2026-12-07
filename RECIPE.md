# my-prs

The open pull requests and merge requests the user authored on GitHub, GitLab
and Azure DevOps, in a side column of their own.

## What you see

A focusable pane in the `prs` slot: a column right of the agent pane, 25% of
the screen, between 40 and 56 columns wide. It shows a dense list grouped
under Needs you, Ready to merge, Waiting on review and Drafts. Each row has a
CI glyph, a review glyph, the repository, the number, the title and the age. A
detail strip under the list shows the selected one's branch and URL. `F3` or
the **PRs** pill shows and hides the column. The column starts hidden.

## Interface

- Reads, through its helper `bin/my-prs` (Python 3, standard library only):
  - `gh auth status --json hosts`, then `gh api --hostname <host> graphql`
    once per logged-in GitHub host.
  - `glab auth status --all --output json`, then
    `glab api --hostname <host> graphql` once per logged-in GitLab host.
  - `az account show`, then `az rest` with the Azure DevOps resource: the
    profile, the organizations, one pull request search per organization and
    one policy call per pull request. A logged-out `az` means `az login`.
  - `git config --get remote.origin.url` in each repository thurbox knows, to
    find a local clone for a pull request.
  - From thurbox: `thurbox.repos`, `thurbox.sessions`, `thurbox.agents`,
    `store.selected`, `thurbox.ui_dir`, `thurbox.taken_at_ms`,
    `thurbox.hover`.
- Runs: the helper, through the `run` capability. It starts a session through
  the `sessions` capability when the user presses `s`.
- Writes: `$XDG_CACHE_HOME/thurbox-my-prs/list.tsv`, the last answer, and
  `$XDG_CACHE_HOME/thurbox-my-prs/azure-ids.json`, the user's Azure DevOps
  identity per organization. Nothing else.
- Exposes:
  - The `prs` slot, filled by the lines in `layout/column.snippet`.
  - `store["panels.prs"]`: `true` when the column is shown.
  - Palette actions `myprs.toggle`, `myprs.open`, `myprs.copy`,
    `myprs.session`, `myprs.refresh`. Pane actions `myprs.next`,
    `myprs.previous`, `myprs.group`, `myprs.look`. None takes arguments.
  - Its state in `thurbox-cli ui state`, mod `myprs`:
    `{ group, look, count, selected, run }`.
  - The file `list.tsv`, one tab-separated record per line: `forge`, `pr` and
    `fetched` records. The README's Interface section gives every field.
  - No setting and no `user.*` event.
- Keys: `F3` (global) shows or hides the column. While it is focused: `↑` `↓`
  `j` `k`, `enter` or `o` opens, `y` copies the URL, `s` starts a session, `g`
  groups by state or repository, `v` switches list and cards, `r` refreshes.

## Setup

1. Back up `layout.lua` in the interface directory.
2. Add the lines from `thurbox-my-prs/layout/column.snippet` inside the
   `columns` block of `layout.lua`, after the `center` entry, indented to match
   it.
3. Run `thurbox-cli mod check`.
4. Make sure at least one forge CLI is installed and logged in: `gh auth
   login`, `glab auth login` or `az login`. Ask the user which ones they use.
   Do not log in for them.

## Integration

- This mod provides `prs`: the file
  `$XDG_CACHE_HOME/thurbox-my-prs/list.tsv`, with the user's open pull
  requests and merge requests. If an installed mod accepts `prs`, tell the
  user it can read that file, and point it there only if they agree.
- This mod accepts no topic.

## Watch out

- Every refresh calls the network: once at start, every 5 minutes while the
  screen redraws, and on `r`. Azure DevOps costs one extra call per pull
  request, for its policies.
- It runs `gh`, `glab`, `az`, `git` and `python3` on this machine. It never
  reads or prints a token: each CLI signs its own calls.
- A missing or logged-out CLI is a state in the pane, not an error.
- The column takes a quarter of the screen. On a small screen, lower `pct` or
  `max` in the lines you added to `layout.lua`.
- `F3` is a global key. `thurbox-cli mod check` names a clash with another
  mod's key.

## Remove

1. Remove the lines you added to `layout.lua`, or restore its backup.
2. Delete `$XDG_CACHE_HOME/thurbox-my-prs/` if the user wants the cache gone.
3. If another mod was pointed at `list.tsv`, clear that setting in it.

## Done when

`thurbox-cli mod check` exits 0 and loads `myprs`. `F3` shows the column
right of the agent pane, with the user's pull requests or a clear state for
each forge.
