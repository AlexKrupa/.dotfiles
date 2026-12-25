# review-pr evals

Regression evals for the review watch of the `review-pr` skill (`review.md` in
`~/src/me/watchd/references/`, and the section "Review watch" of the skill). Each eval builds a
small notes-app repo with a reviewed PR branch and a review file. It runs the prompt with headless
`claude -p`. Fixed checks grade the report, the branch state, the reply of the first turn, and the
transcript.

## Files

- `evals.json` - evals, prompts, checks, and pattern sets. `common_checks` apply to every eval
  unless it sets `"common": false` or lists ids in `common_skip`.
- `fixtures/*.sh` - one repo builder per eval. The header comment tells what the eval tests.
  `review-base.sh` writes the review file to `~/.ai/<repo-slug>/reviews/`.
- `run.py` - builds the repos, runs `claude -p`, copies the review files to `outputs/reviews/`,
  writes `outputs/git-state.txt`, deletes `~/.ai/<repo-slug>/`, and grades. The runs use a temp
  `XDG_STATE_HOME`, and thus not the real daemon.
- `shims/glab` - `run.py` puts it on PATH. It fails each `api` call of `watchd check` with exit 1.
  All other calls fail too, except `auth`.
- `shims/watchd` - `run.py` puts it on PATH. It saves the JSON of `watchd report` to
  `<repo>.host/report.json`. All other commands run the real `watchd`.
- `grade.py` - report and branch-state check types. It uses the format checks of the `review-diff`
  evals. Writes `grading.json` for skill-creator's viewer.

The shared `harness.py`, `compare.py`, and the fixture helpers are in `~/.config/agents/evals/`.

## Run

```sh
W=~/.ai/ai/evals/review-pr-workspace
./run.py --model opus --effort medium $W/iteration-1                # 6 evals x 3 runs
./run.py --model opus --effort medium $W/iteration-1 watch-amend    # one eval
~/.config/agents/evals/compare.py $W/iteration-1 $W/iteration-2
```

`git fetch` changes the remote-tracking refs, so the evals have no `repo_unchanged` check. The
`branch-stays` check tests the local branch and the working tree.

`run.py` needs `claude -p` with `--permission-mode dontAsk` and an allowlist (`ALLOWED_TOOLS`).
Start it from your own shell, or with `!` in Claude Code.
