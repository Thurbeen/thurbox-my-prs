# thurbox-my-prs

The open pull requests and merge requests you authored, in a thurbox pane of
their own. It covers every GitHub host `gh` is logged into and every GitLab host
`glab` is logged into, across all your organizations. The pane is a side
column right of the agent pane. It groups them by what each one waits on: you,
a merge, a review, or nothing yet.

![My PRs: a column right of the agent pane with a dense list under needs you, ready to merge, waiting on review and drafts, each row with CI and review glyphs, repository, number, title and age](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/after-list.png)

## Install

```sh
thurbox-cli mod install git+https://github.com/Thurbeen/thurbox-my-prs
```

This clones the repository to `<interface dir>/thurbox-my-prs/`, including the
helper `bin/my-prs`.

The pane fills a column of its own, the `prs` slot, so `layout.lua` needs one
entry. Back the file up, then add these lines inside the `columns` block,
after the `center` entry, so the column sits right of the agent pane:

```lua
local prs_slots = ctx.slots
local prs_fills = type(prs_slots) ~= "table" or prs_slots.prs == true
if panels.shown("prs") and prs_fills then
  columns[#columns + 1] = { slot = "prs", pct = 25, min = 40, max = 56 }
end
```

The same lines are in `layout/column.snippet`. Then run `thurbox-cli mod check`.

`F3` or the **PRs** pill in the action band shows the column and focuses it,
and `F3` again hides it. **My PRs: show or hide** in the command palette
(`Ctrl+P`) does the same. The column starts hidden, like the other optional
columns. Below the layout's two-panel width (80 columns by default) thurbox
shows only the agent pane, and the column with it is not drawn.

Requirements:

- thurbox 3.40.0 or later.
- `python3` on PATH. The helper uses only its standard library.
- `gh`, logged in, for GitHub. `glab`, logged in, for GitLab. Either one alone
  works. The pane shows a missing or logged-out CLI as a state of its own.
- `git`, to match a pull request to a local clone for `s`.
- For `y`: `wl-copy`, `xclip`, `xsel`, `pbcopy` or `clip.exe`.

The pane declares two capabilities: `run`, to run the helper, and `sessions`,
for `s`.

## Use

| Key | Mouse | Does |
| --- | --- | --- |
| `↑` `↓` `j` `k` | wheel | Move the selection |
| | click | Select a row |
| `enter` `o` | double-click | Open the selected PR in the browser |
| `y` | | Copy its URL |
| `s` | | Start a session on its branch, in a worktree of a local clone |
| `g` | | Group by state or by repository |
| `v` | | Switch between the list and cards |
| `r` | | Refresh now |
| `F3` | **PRs** pill | Show or hide the column |

The list is the default look: column headers, a rule per group and a coloured
bar on each row. `v` shows the same rows as cards, and `g` groups them by
repository. The detail strip under the list shows the selected PR's CI,
review, age, branch and URL. Click the URL to open it.

A row's group comes from its state, in this order:

| Group | When |
| --- | --- |
| Needs you | Changes requested, CI failing, or a merge conflict |
| Ready to merge | Approved, and CI passed or there is none |
| Waiting on review | Anything else that is not a draft |
| Drafts | A draft, whatever its CI says |

`s` looks for a repository thurbox knows whose `origin` is the PR's
repository: first the repositories thurbox remembers, then each session's
directory. The session gets a worktree on the PR's branch. It runs the agent
of the selected session, or else Fleet's first harness. When there is no
clone, the pane says so and starts nothing.

### Refresh and cache

Each refresh makes one GraphQL call per logged-in host: a search for
`is:pr is:open author:@me archived:false` on GitHub, and
`currentUser.authoredMergeRequests(state: opened)` on GitLab. Each call
returns up to 100 items, most recently updated first.

The pane refreshes when its answer is 5 minutes old and the screen redraws,
and when you press `r`. The helper keeps the last answer in
`$XDG_CACHE_HOME/thurbox-my-prs/list.tsv` (`~/.cache/thurbox-my-prs/list.tsv`
by default). The pane draws that answer at once on start, before the first
network answer arrives.

### Width

The column takes 25% of the screen, between 40 and 56 columns. Rows adapt to
its width, and every row keeps its CI glyph, review glyph and age:

| Inner width | Row |
| --- | --- |
| 100 columns and more | CI, review chip, `owner/repo`, number, title, reason, age |
| 72 to 99 | CI, review chip, repository name, number, title, age |
| 46 to 71 | CI and review glyphs, repository name, number, title, age |
| 36 to 45 | CI and review glyphs, repository name, title, age |
| under 36 | CI and review glyphs, title, age |

The default column gives the 46-to-71 row on a wide screen and the 36-to-45
row at its 40-column minimum. Raise `pct` or `max` in `layout.lua` for the
wider rows. Under 76 columns the summary turns into glyph counts. The forge
line, the detail strip and the empty state wrap instead of cutting text.

## Interface

What the mod reads and what it exposes. It reads nothing from other mods and
writes nothing for them.

### Reads

| What | Exact name | Shape |
| --- | --- | --- |
| GitHub hosts | `gh auth status --json hosts` | `{ hosts = { [host] = { { state, active, login, error? } } } }`; the active account per host |
| GitHub PRs | `gh api --hostname <host> graphql`, the search above | `viewer.login`; per PR `number`, `title`, `url`, `isDraft`, `createdAt`, `updatedAt`, `headRefName`, `reviewDecision`, `mergeable`, `repository.nameWithOwner`, the last commit's `statusCheckRollup.state` |
| GitLab hosts | `glab auth status --all --output json` | `{ hosts = { { host, state, error? } } }` |
| GitLab MRs | `glab api --hostname <host> graphql`, the query above | `currentUser.username`; per MR `iid`, `title`, `webUrl`, `draft`, `createdAt`, `updatedAt`, `sourceBranch`, `approved`, `detailedMergeStatus`, `conflicts`, `project.fullPath`, `headPipeline.status` |
| Local clones | `git -C <path> config --get remote.origin.url` | a remote URL, matched as `host` and `owner/repo` |
| thurbox | `thurbox.repos[i].path`, `thurbox.sessions[i].cwd`, `.id`, `.agent`, `thurbox.agents[1].name`, `store.selected`, `thurbox.ui_dir`, `thurbox.taken_at_ms`, `thurbox.hover.id` | thurbox API 6 |

### Exposes

| What | Exact name | Shape |
| --- | --- | --- |
| Pane | `myprs`, slot `prs` | focusable |
| Layout entry | `layout/column.snippet` | the `prs` column, `pct = 25, min = 40, max = 56`, after `center` |
| Column state | `store["panels.prs"]`, through `lib/panels` | `true` shown, `false` or nil hidden |
| Key | `F3` | `myprs.toggle` |
| Pill | **PRs** | `myprs.toggle` |
| Palette actions | `myprs.toggle`, `myprs.open`, `myprs.copy`, `myprs.session`, `myprs.refresh` | no arguments |
| Pane actions | `myprs.next`, `myprs.previous`, `myprs.group`, `myprs.look` | no arguments |
| UI state | `thurbox-cli ui state`, mod `myprs` | `{ group = "state"\|"repo", look = "cards"\|"table", count = <rows>, selected = <url>, run = "pending"\|"done"\|"failed"\|"none" }` |
| Cache | `$XDG_CACHE_HOME/thurbox-my-prs/list.tsv` | the last `list` answer, below |
| CLI | `bin/my-prs list [--cached] [-- <repo path>...]`, `bin/my-prs copy <url>` | tab-separated lines, below |

`list` prints one line per record, fields separated by tabs:

| Record | Fields |
| --- | --- |
| `forge` | kind (`github`/`gitlab`), host (`-` when none), state (`ok`, `missing`, `logged-out`, `error`), login, message |
| `pr` | kind, host, repository, number, title, URL, draft (`1`/`0`), CI (`pass`, `fail`, `pending`, `none`), review (`approved`, `changes`, `required`, `none`), conflict (`1`/`0`), created, updated, branch, local clone path (empty when none) |
| `fetched` | the time of the answer, ISO 8601 UTC |

`list --cached` prints the cache and asks no forge. `copy` prints `ok<TAB>copied`,
or `error<TAB><message>` with exit status 1.

## Develop

| Command | Proves |
| --- | --- |
| `selene . && stylua --check .` | The Lua is sound and stays in the mod sandbox |
| `tests/run.sh` | The pure model under Lua 5.4, and the helper against a fake `gh` and `glab` |
| `tests/e2e/pane.sh` | The column in a real thurbox: F3, keys, mouse, palette, open, copy, a session on a PR's branch |
| `tests/e2e/states.sh` | The empty state, a missing `gh` with a logged-out `glab`, and a narrow pane |
| `tests/no-media.sh` | No picture or recording is committed: they ship as release assets |
| `demo/record.sh` | Records the release pictures and `demo.gif` with the Doom theme, into `dist/media/` |

The end-to-end tests run under a throwaway HOME, with a PATH that holds no real
`gh` or `glab`, and with mock data only.

### Before and after

| Before | After |
| --- | --- |
| ![thurbox without the column: no PRs pill](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/before-sessions.png) | ![The column right of the agent pane, as a list](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/after-list.png) |
| ![The palette has no PR command](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/before-palette.png) | ![Hover marks a row with ▎](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/after-hover.png) |
| | ![Cards by state, on v](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/after-cards.png) |
| | ![Cards by repository, on g](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/after-by-repo.png) |
| | ![gh missing and glab logged out](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/state-logged-out.png) |
| | ![A narrow pane](https://github.com/Thurbeen/thurbox-my-prs/releases/download/v0.1.0/state-narrow.png) |
