# Workflow adapter: Superpowers

Everything that depends on the workflow plugin is in this folder, for the main session to read. To
use another plugin, add a folder next to this one and set `workflow.instructions` to its `rules.md`.
Keep the same file names and the same `open-findings.sh` output format.

| Part             | Superpowers                                                                                                                                                                                                                              |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Plan handoff     | `superpowers:writing-plans` ends with "Plan complete and saved to `<path>`".                                                                                                                                                             |
| Execution skill  | Plan: `superpowers:executing-plans`. Bounded spec: `superpowers:test-driven-development`, the bounded path of `superpowers:brainstorming`. `superpowers:subagent-driven-development` is not used, because it does its own orchestration. |
| Chains           | A plan is always one chain. The ledger of `executing-plans` supports only one implementer.                                                                                                                                               |
| End of execution | Skip the execution skill's final review and finishing steps. Keep the plan workspace.                                                                                                                                                    |
| Plan workspace   | `.superpowers/sdd/<dir>/` in the repo, with a `plan-path` marker file that contains the plan path.                                                                                                                                       |
| Open findings    | `open-findings.sh '<plan path>'` prints the workspace path, then a file with the deferred findings and the rulings of the execution ledger.                                                                                              |
