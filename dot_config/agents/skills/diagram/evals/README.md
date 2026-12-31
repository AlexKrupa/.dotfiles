# diagram evals

Regression evals for the `diagram` skill. Each eval builds a small git repo, runs `/diagram` in it
with headless `claude -p`, and grades the Mermaid blocks of the final reply with fixed checks.

These evals check the diagrams for all skills that use `diagram`. The evals of the other skills
check only that the diagram is there.

## Files

- `evals.json` - evals, prompts, and checks. `common_checks` apply to every eval.
- `fixtures/*.sh` - one repo builder per change, and `shop.sh` with code that does not change. The
  header comment lists the correct content of the diagram. `gradle-lib.sh` has the Gradle helpers.
- `run.py` - builds the repos, runs `claude -p`, moves the C4 pages out of `~/.ai/`, and grades.
- `grade.py` - diagram check types. Writes `grading.json` for skill-creator's viewer.
- `mermaid.py` - parser for the flowcharts that the skill writes.
- `grade_test.py` - tests for the format checks. No LLM. The examples in `SKILL.md` must pass the
  checks, so run it after each change to them.

The shared harness, `compare.py`, and the fixture helpers are in `~/.config/agents/evals/`.

## Run

```sh
W=~/.ai/ai/evals/diagram-workspace
python3 -m unittest grade_test
./run.py $W/iteration-2               # 9 evals x 3 runs, live skill
./run.py $W/iteration-2 units-change  # one eval
~/.config/agents/evals/compare.py $W/iteration-1 $W/iteration-2
```

Run the full set after a change to the skill, then compare the two iterations. A drop of one run in
three can be noise. Run that eval again before you act on it.

The checks do not draw the diagrams. The tests of `~/.local/bin/diagram-renderer` do that.

`run.py` needs `claude -p` with `--permission-mode dontAsk` and an allowlist (`ALLOWED_TOOLS`).
Start it from your own shell, or with `!` in Claude Code.

To see the outputs, run skill-creator's `eval-viewer/generate_review.py` on the iteration dir.
