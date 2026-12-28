# refine evals

Regression evals for the `refine` skill: when it proposes child works, and if it finds an overlap
with another open work. Each eval builds a small git repo with linked worktrees and works in kamaji,
runs `/refine <idea>` in it with headless `claude -p`, and grades the reply with fixed checks.

| Eval          | The idea                                              | Expected                             |
| ------------- | ----------------------------------------------------- | ------------------------------------ |
| `settled`     | three parts with no open questions                    | no split                             |
| `needs-input` | one part needs decisions of the user in many rounds   | a child work for this part           |
| `long-wait`   | one part waits for the review of another team         | a child work for this part           |
| `overlap`     | the same new class as in the spec of another open work | the user hears about the other work |

## Files

- `evals.json` - evals, prompts, and checks. `common_checks` apply to every eval.
- `fixtures/reader.sh` - builds the repo, its worktrees, and the works.
- `run.py` - builds the repos, runs `claude -p`, and grades. The runs have their own kamaji daemon.
- `grade.py` - grades again.

The shared harness, `compare.py`, and the fixture helpers are in `~/.config/agents/evals/`.

## Run

```sh
W=~/.ai/ai/evals/refine-workspace
./run.py $W/iteration-2 -n 1      # each eval once
./run.py $W/iteration-2 overlap   # one eval, 3 runs
```

A run has one turn, so the prompts of the split evals ask for the proposal at once, with no
interview. What happens after the approval of a split is not in these evals.
