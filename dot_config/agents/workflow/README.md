# Workflow adapters

Each folder here is an adapter for one workflow plugin. The `workflow.adapter` key of the watchd
config picks the folder (default `superpowers`). Read it with `watchd config get workflow.adapter`.
Each adapter folder has the same file names:

| File | Reader | Required |
| --- | --- | --- |
| `phases.toml` | the agent: skill of each phase | yes |
| `execution.sh` | `exec.sh`: `modes`, `execution_skill`, `execution_end` | yes |
| `execution.md` | the `exec` agent: rule to pick a mode | with 2 or more modes |
| `progress.sh` | watchd: `<plan>` prints `N M`, or nothing | no |
| `open-findings.sh` | the review session | no |

`phases.toml` has these keys: `design`, `diagnose`, `probe`, `spec`, `plan`, `review`, and
`pr-draft`. Each value is a skill name.

Each adapter turns off the review and the finish of its framework. `review-me` and `draft-pr` stay
the only review and PR steps.

The `superpowers` adapter also has `workspace.sh`. `open-findings.sh` and `progress.sh` source it to
find the workspace of a plan. `*.test.sh` files check the scripts.
