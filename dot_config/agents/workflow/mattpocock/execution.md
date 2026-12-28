# Workflow adapter: mattpocock

Everything that depends on the workflow plugin is in this folder, for the main session to read. The
skills are from https://github.com/mattpocock/skills.

| Part             | mattpocock                                                                                                                                 |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Plan handoff     | `to-tickets` ends with "Plan complete and saved to `<path>`" (see `rules.md`).                                                             |
| Execution skill  | `implement`. The subagent for a chain follows it. If it cannot run the skill, it reads the skill's `SKILL.md`, as described in `rules.md`. |
| End of execution | Follow "Execution rules" before the first task. Skip the code review and the PR steps of the skill.                                        |
| Plan workspace   | None. Progress is tracked in the plan file, in the `**Status:**` line of each task.                                                        |
| Open findings    | None. The adapter has no `open-findings.sh`.                                                                                               |

## Execution rules

These rules override `implement`.

- The plan is the input to the skill. Its `### Task N` sections are the tickets. The
  `**Blocked by:**` line of a task lists the tasks that must be done first.
- `tdd` uses the test seams from the spec without asking about them.
- Commit on the work branch. Each task is one or more atomic commits.
- After a task, set its `**Status:**` line in the plan to `done`. The plan is outside the repo.
- Do not run `code-review`, open a PR, or close tickets. The main session does the review and the PR
  draft.
- If the plan has a `## Branches` section, finish the tasks of one branch before you start the next.
