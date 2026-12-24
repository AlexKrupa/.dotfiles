# Workflow adapter: Superpowers

The main session gets every part that depends on the workflow plugin from this folder. To use
another plugin, add a folder next to this one and set `workflow.instructions` to its `rules.md`.
Keep the file names and the output of `open-findings.sh`.

| Part             | Superpowers                                                                                                                                                                                                                         |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Plan handoff     | `superpowers:writing-plans` ends with "Plan complete and saved to `<path>`".                                                                                                                                                        |
| Execution skill  | Plan: `superpowers:executing-plans`. Bounded spec: `superpowers:test-driven-development`, the bounded path of `superpowers:brainstorming`. `superpowers:subagent-driven-development` is not used: it is an orchestrator of its own. |
| Chains           | A plan is always one chain. The ledger of `executing-plans` supports only one implementer.                                                                                                                                          |
| End of execution | Skip the final review and the finish of the execution skill. Keep the plan workspace.                                                                                                                                               |
| Plan workspace   | `.superpowers/sdd/<dir>/` in the repo, with a `plan-path` marker file that has the plan path.                                                                                                                                       |
| Open findings    | `open-findings.sh '<plan path>'` prints the workspace path, then a file with the deferred findings and the rulings of the execution ledger.                                                                                         |
