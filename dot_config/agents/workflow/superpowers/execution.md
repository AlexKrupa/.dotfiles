# Workflow adapter: Superpowers

`exec` gets every part that depends on the workflow plugin from this folder. To use another
plugin, add a folder next to this one and set `workflow.adapter`. Keep the file names, the
`execution.sh` interface, and the output of `open-findings.sh`.

| Part | Superpowers |
| --- | --- |
| Plan handoff | `superpowers:writing-plans` ends with "Plan complete and saved to `<path>`". |
| Modes | `subagent`, `native`. `modes` in `execution.sh` has the same list. |
| Execution skill | `subagent`: `superpowers:subagent-driven-development`. `native`: `superpowers:executing-plans`. `execution_skill` in `execution.sh` has the same map. |
| End of execution | Skip the final review and the finish of the execution skill. Keep the plan workspace. `execution_end` in `execution.sh` has the same sentence. |
| Plan workspace | `.superpowers/sdd/<dir>/` in the repo, with a `plan-path` marker file that has the plan path. |
| Open findings | `open-findings.sh '<plan path>'` prints the workspace path, then a file with the deferred findings and the rulings of the execution ledger. |

## Mode rule

If the skill arguments have a mode, use it. Else, ignore the recommendation in the handoff, and use
the first rule that matches:

1. The plan and the code that it touches fit in the context that the execution has, with space
   left: `native`. Estimate the size from the plan. Do not read the code for this.
   - Without `keep`, the execution has a full session with only the plan in it. Thus `native` can
     run a longer plan than the planning session assumed.
   - With `keep`, the execution has only the context that is left in this session.
2. Else: `subagent`.
