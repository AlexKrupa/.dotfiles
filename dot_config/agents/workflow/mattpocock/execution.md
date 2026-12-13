# Workflow adapter: mattpocock

`exec` gets every part that depends on the workflow plugin from this folder. The skills are from
https://github.com/mattpocock/skills. `install-skills.sh` installs them.

| Part | mattpocock |
| --- | --- |
| Plan handoff | `to-tickets` ends with "Plan complete and saved to `<path>`" (see `rules.md`). |
| Modes | `native`, `subagent`. `modes` in `execution.sh` has the same list. |
| Execution skill | `native`: `implement`. `subagent`: `implement-spec`. `execution_skill` in `execution.sh` has the same map. |
| End of execution | Follow "Execution rules" before the first task. Skip the code review and the PR steps of the skill. `execution_end` in `execution.sh` has the same rule. |
| Plan workspace | None. The plan file has the progress: the `**Status:**` line of each task. |
| Open findings | None. The adapter has no `open-findings.sh`. |

## Mode rule

If the skill arguments have a mode, use it. Else, use the first rule that matches:

1. The plan and the code that it touches fit in the context that the execution has, with space
   left: `native`. Estimate the size from the plan. Do not read the code for this.
   - Without `keep`, the execution has a full session with only the plan in it.
   - With `keep`, the execution has only the context that is left in this session.
2. Else: `subagent`.

## Execution rules

These rules override `implement` and `implement-spec`.

All modes:

- The plan is the input of the skill. Its `### Task N` sections are the tickets. The
  `**Blocked by:**` line of a task gives the tasks that must be done before it.
- `tdd` uses the seams of the spec and asks no question about them.
- Commit on the work branch. Each task is one or more atomic commits.
- After a task, set its `**Status:**` line in the plan to `done`. The plan is outside the repo.
- Do not run `code-review`, open a PR, or close tickets. The review handoff does the review and the
  PR draft.
- With a `## Branches` section, work the tasks of one branch, then go to the next branch.

`subagent` mode, in place of the steps of `implement-spec`:

1. The frontier is the tasks that are not done, that no subagent works on, and whose blocking
   tasks are all done. No task of the frontier blocks another, so they can run in parallel.
2. If the frontier has one task and no other subagent runs, give the task to a new subagent on the
   work branch, with no worktree.
3. Else, start one new subagent for each task of the frontier, in the background, with the Agent
   tool and `isolation: "worktree"`. There is no integration branch and no merger subagent.
4. Each parallel subagent runs `tdd`, commits in its worktree, then rebases its branch onto the
   tip of the work branch. It resolves each conflict itself: it reads the task and the commits of
   both sides, keeps the intent of both, and runs the tests of the changed code. It never uses
   `--abort`. Then it reports done.
5. When a parallel subagent reports done, cherry-pick its commits onto the work branch, in task order. If
   the tip moved after its rebase and the cherry-pick conflicts, abort the cherry-pick and ask the
   same subagent with `SendMessage` to rebase again.
6. Remove the worktree and the branch of each merged subagent.
7. Set the `**Status:**` line, then compute the frontier again. Continue until all tasks are done.
