# Workflow adapter: ak

The skills are in `skills/workflow/`.

| Part | ak |
| --- | --- |
| Plan handoff | `breakdown` ends with "Plan complete and saved to `<path>`". |
| Modes | One, `default`. `develop` decides when it uses subagents. |
| Execution skill | `develop` |
| End of execution | `develop` has no review and no PR step. |
| Plan workspace | None. The plan has the progress: the `**Status:**` line of each task. |
| Open findings | None. The `## Deviations` section of the plan or the spec has the deviations. |

## Effort rule

The tasks leave the implementation open by design. This alone is no reason for `high`.

- `medium`: the default.
- `high`: a task has an unknown that the spec does not settle, or an error is hard to see in a
  test, for example in concurrency or a data migration.
