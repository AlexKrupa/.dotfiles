# Workflow adapter: Superpowers

`exec` gets every part that depends on the workflow plugin from this folder. To use another
plugin, replace the folder. Keep the file names, the `adapter.sh` interface, and the output of
`open-findings.sh`.

| Part | Superpowers |
| --- | --- |
| Plan handoff | `superpowers:writing-plans` ends with "Plan complete and saved to `<path>`". |
| Execution skill | `subagent`: `superpowers:subagent-driven-development`. `native`: `superpowers:executing-plans`. `execution_skill` in `adapter.sh` has the same map. |
| End of execution | Skip the final review and the finish of the execution skill. Keep the plan workspace. `execution_end` in `adapter.sh` has the same sentence. |
| Plan workspace | `.superpowers/sdd/<dir>/` in the repo, with a `plan-path` marker that names the plan. |
| Open findings | `open-findings.sh '<plan path>'` prints the workspace path, then a file with the deferred findings and the rulings of the execution ledger. |
