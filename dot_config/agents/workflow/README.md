# Workflow adapters

Each folder here is an adapter for one set of workflow skills:

- `ak`: the own skills in `skills/workflow/`.
- `superpowers`: https://github.com/obra/superpowers, the Claude Code plugin.
- `mattpocock`: https://github.com/mattpocock/skills. `install-skills.sh` installs its skills.

The `workflow.adapter` key of the watchd config has the name of the active folder (default
`superpowers`). The user config `~/.config/watchd/config.toml` sets `ak`. Read the key with
`watchd config get workflow.adapter`. To use another adapter in one repo, set the key in the
`.watchd.toml` of the main worktree:

```toml
[workflow]
adapter = "mattpocock"
```

Each adapter folder has the same file names:

| File | Reader | Required |
| --- | --- | --- |
| `phases.toml` | the agent: skill of each phase | yes |
| `rules.md` | the agent, before the entry phase: overrides of other skills and hooks | yes |
| `execution.sh` | `exec.sh`: `modes`, `execution_skill`, `execution_end` | yes |
| `execution.md` | the `exec` agent: plan handoff, end of execution, rule to pick a mode, optional effort rule | yes |
| `progress.sh` | watchd: `<plan>` prints `N M`, or nothing | no |
| `open-findings.sh` | the review session | no |

`phases.toml` has these keys: `design`, `diagnose`, `probe`, `spec`, `plan`, `review`, and
`pr-draft`. Each value is a skill name.

If the skills of an adapter have their own review and finish, the adapter turns them off.
`review-me` and `draft-pr` stay the only review and PR steps.

The `superpowers` adapter also has `workspace.sh`. `open-findings.sh` and `progress.sh` source it to
find the workspace of a plan. `*.test.sh` files check the scripts.
