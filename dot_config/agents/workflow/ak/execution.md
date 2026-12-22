# Workflow adapter: ak

The skills are in `skills/workflow/`.

| Part             | ak                                                                                                           |
| ---------------- | ------------------------------------------------------------------------------------------------------------ |
| Plan handoff     | `breakdown` ends with "Plan complete and saved to `<path>`".                                                 |
| Execution skill  | `develop`. The subagent of a chain reads `~/.config/agents/skills/workflow/develop/SKILL.md` and follows it. |
| End of execution | `develop` has no review and no PR step. It ends with a report to the main session.                           |
| Plan workspace   | None. The plan has the progress: the `**Status:**` line of each task.                                        |
| Open findings    | None. The `## Deviations` section of the plan or the spec has the deviations.                                |
