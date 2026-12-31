# draft-pr evals

Regression evals for the `draft-pr` skill. Each eval builds a small notes-app repo and runs
`/draft-pr` in it with headless `claude -p`. Fixed checks grade the PR file, the branch state, the
reply of the first turn, and the transcript.

## Files

- `evals.json` - evals, prompts, checks, and pattern sets. `common_checks` apply to every eval
  unless it sets `"common": false` or lists ids in `common_skip`.
- `fixtures/*.sh` - one repo builder per eval. The header comment lists what the eval tests. The
  base repo is `draft-ticket`'s `notes-app.sh`. `type-diagram` uses a fixture of the `diagram`
  evals. It checks only that the diagram is there, because the `diagram` evals check the diagrams.
- `run.py` - builds the repos, runs `claude -p`, copies the PR file from `~/.ai/<repo-slug>/prs/` to
  `outputs/prs/`, writes `outputs/git-state.txt`, deletes `~/.ai/<repo-slug>/`, and grades. The runs
  use a temp `XDG_STATE_HOME`, and thus not the real daemon.
- `shims/git-spice` - `run.py` puts it on PATH. In the fixture repos, `submit` pushes to the local
  bare `origin`, and `log --json` gets `change` objects from `<repo>.changes.json`.
- `shims/adb`, `shims/emulator`, `shims/android` - report that there is no device and no AVD, so that
  no eval starts the real adb server.
- `grade.py` - PR and branch-state check types. Writes `grading.json` for skill-creator's viewer.

`harness.py`, `compare.py`, and the fixture helpers are in `~/.config/agents/evals/`.

## Run

```sh
W=~/.ai/ai/evals/draft-pr-workspace
./run.py --model opus --effort medium $W/iteration-1              # 17 evals x 3 runs, live skill
./run.py --model opus --effort medium $W/iteration-1 stack-fixup  # one eval
~/.config/agents/evals/compare.py $W/iteration-1 $W/iteration-2
```

Use Opus with `--effort medium`, the usual setup for PR work.

The evals that write a PR file change the fixture repo on purpose (git-spice setup, track, sync,
restack, squash). They have no `repo_unchanged` check. Their `state_*` checks test the branch state.

The `watch-*` evals test the `mine` watch rules of `~/src/me/kamaji/references/author.md` and the
skill `fix-pr`. The agent finds the skill with `kamaji config get roles.mine.skill`, so
`~/.config/kamaji/config.toml` must have `fix-pr` there. Each prompt has the output of one watch
result. Each fixture has a forge file with fake commands in `<repo>.host/`. They have
`"common": false`, because they write no PR file. `watch-lint` and `watch-obvious-fix` change the
fixture repo on purpose.

`run.py` needs `claude -p` with `--permission-mode dontAsk` and an allowlist (`ALLOWED_TOOLS`).
Start it from your own shell, or with `!` in Claude Code.

To see the outputs, run skill-creator's `eval-viewer/generate_review.py` on the iteration dir.
