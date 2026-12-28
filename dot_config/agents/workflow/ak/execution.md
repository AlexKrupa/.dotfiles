# Workflow adapter: ak

The skills are in `../../skills/workflow/`, relative to this file.

| Part             | ak                                                                                                                     |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------- |
| Plan handoff     | `breakdown` ends with "Plan complete and saved to `<path>`".                                                           |
| Execution skill  | `develop`. The subagent for a chain reads `develop/SKILL.md` in that folder and follows it. Give it the absolute path. |
| End of execution | `develop` has no review or PR step. It ends with a report to the main session.                                         |
| Plan workspace   | None. Progress is tracked in the plan, in the `**Status:**` line of each task.                                         |
| Open findings    | None. Deviations are listed in the `## Deviations` section of the plan or spec.                                        |
