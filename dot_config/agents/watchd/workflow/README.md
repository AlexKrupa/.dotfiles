# Workflow adapters

`workflow.md` has the rules that all adapters share. Each folder here is an adapter for one set of
workflow skills:

- `ak`: the own skills in `../skills/workflow/`.
- `superpowers`: https://github.com/obra/superpowers, the Claude Code plugin.
- `mattpocock`: https://github.com/mattpocock/skills

The `workflow.adapter` key of the watchd config has the name of the active folder (default
`superpowers`). Set it for all repos in the user config `~/.config/watchd/config.toml`. Read the key
with `watchd config get workflow.adapter`. To use another adapter in one repo, set the key in the
`.watchd.toml` of the main worktree:

```toml
[workflow]
adapter = "mattpocock"
```

The skills and hooks of an adapter that you do not use can still affect a session. Turn them off in
the harness. In Claude Code, disable the plugin in `enabledPlugins`, or set `user-invocable-only` in
`skillOverrides` for each skill that the agent can start by itself.

Each adapter folder has the same file names:

| File               | Reader                                                                                                               | Required |
| ------------------ | -------------------------------------------------------------------------------------------------------------------- | -------- |
| `phases.toml`      | `watchd config get phases.<phase>`: skill of each phase                                                              | yes      |
| `rules.md`         | the agent, before the entry phase: overrides of other skills and hooks                                               | yes      |
| `execution.md`     | the main session: plan handoff, execution skill of a chain subagent, end of execution, plan workspace, open findings | yes      |
| `progress.sh`      | watchd: `<plan>` prints `N M`, or nothing                                                                            | no       |
| `open-findings.sh` | the main session, for the review subagent                                                                            | no       |

`phases.toml` has these keys: `design`, `diagnose`, `probe`, `spec`, and `plan`. Each value is a
skill name. `[phases]` of the watchd config wins over `phases.toml`. The skills of `review` and
`pr-draft` are not in this folder, so set them in the user config:

```toml
[phases]
review = "<review skill>"
pr-draft = "<PR skill>"
```

The `[skills]` table of the watchd config can map each skill to a wrapper, for example
`my-pr = "team-pr"`. `watchd config get phases.<phase>` prints the skill that runs for a phase.

If the skills of an adapter have their own review and finish, the adapter turns them off. The skills
of `review` and `pr-draft` stay the only review and PR steps.

The `superpowers` adapter also has `workspace.sh`. `open-findings.sh` and `progress.sh` source it to
find a plan's workspace. `*.test.sh` files check the scripts.
