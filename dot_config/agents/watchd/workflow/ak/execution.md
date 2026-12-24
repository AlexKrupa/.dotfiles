# Workflow adapter: ak

The skills are in `../../skills/workflow/`, relative to this file.

| Part             | ak                                                                                                                    |
| ---------------- | --------------------------------------------------------------------------------------------------------------------- |
| Plan handoff     | `breakdown` ends with "Plan complete and saved to `<path>`".                                                          |
| Execution skill  | `develop`. The subagent of a chain reads `develop/SKILL.md` of that folder and follows it. Give it the absolute path. |
| End of execution | `develop` has no review and no PR step. It ends with a report to the main session.                                    |
| Plan workspace   | None. The plan has the progress: the `**Status:**` line of each task.                                                 |
| Open findings    | None. The `## Deviations` section of the plan or the spec has the deviations.                                         |
