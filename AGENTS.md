# Agent rules

thurbox-my-prs is a thurbox interface pane (Lua) and a helper
(`bin/my-prs`, Python 3 standard library). Read README.md first.

- For an issue, first write an end-to-end test that reproduces it, and see it
  fail for the intended reason. New behaviour starts with a failing test.
- Never give estimates of time, effort or completion.
- Keep it simple. Prefer a diagram to a long explanation.
- Check versions in registries and release pages; never guess one.
- Write no comments in code.

## Boundaries

- The pane does no I/O of its own. It runs the helper through `run` and draws
  its tab-separated answer. `lib/model.lua` is pure and unit tested.
- The helper only reads: `gh` and `glab` auth status and GraphQL queries,
  `az account show` and Azure DevOps REST GETs through `az rest`, and
  `git config` of local clones. It writes only its cache under
  `$XDG_CACHE_HOME/thurbox-my-prs/`. It never reads or prints a token.
- The mod stands alone: it names, reads and writes for no other mod.
- Tests and captures use mock data and fake `gh`/`glab`/`az`; never a real
  login. The e2e PATH holds no real `gh`, `glab` or `az`.
- No picture, recording or other review capture is committed. Demo media are
  release assets, recorded by `demo/record.sh` with the Doom theme, and the
  README and `mod.toml` link to their release URLs. Review captures go on the
  PR or stay private. `tests/no-media.sh` fails on a committed one.

## Tests

| Command | Proves |
| --- | --- |
| `tests/no-media.sh` | No media file is committed |
| `selene . && stylua --check .` | The Lua is sound and stays in the sandbox |
| `tests/run.sh` | The model under Lua 5.4; the helper against fakes |
| `tests/e2e/pane.sh` | The pane in a real thurbox |
| `tests/e2e/states.sh` | Empty, logged-out and narrow states |

The e2e tests run under a throwaway HOME and refuse an interface outside it.

## Publishing

Publishing uses the `publish` skill and `.publish.yaml`. Squash merge only,
with a conventional PR title.
