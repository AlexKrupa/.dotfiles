# Workflow adapter: mattpocock

The main session gets every part that depends on the workflow plugin from this folder. The skills
are from https://github.com/mattpocock/skills. `install-skills.sh` installs them.

| Part             | mattpocock                                                                                                                      |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Plan handoff     | `to-tickets` ends with "Plan complete and saved to `<path>`" (see `rules.md`).                                                  |
| Execution skill  | `implement`. The subagent of a chain follows it. If it cannot run the skill, it reads the skill's `SKILL.md`, as in `rules.md`. |
| End of execution | Follow "Execution rules" before the first task. Skip the code review and the PR steps of the skill.                             |
| Plan workspace   | None. The plan file has the progress: the `**Status:**` line of each task.                                                      |
| Open findings    | None. The adapter has no `open-findings.sh`.                                                                                    |

## Execution rules

These rules override `implement`.

- The plan is the input of the skill. Its `### Task N` sections are the tickets. The
  `**Blocked by:**` line of a task gives the tasks that must be done before it.
- `tdd` uses the seams of the spec and asks no question about them.
- Commit on the work branch. Each task is one or more atomic commits.
- After a task, set its `**Status:**` line in the plan to `done`. The plan is outside the repo.
- Do not run `code-review`, open a PR, or close tickets. The main session does the review and the PR
  draft.
- With a `## Branches` section, finish the tasks of one branch before the next branch.
