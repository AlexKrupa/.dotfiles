# Workflow adapters

`workflow.md` has the rules that all adapters share. Each folder here is an adapter for one set of
workflow skills:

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

`~/.claude/settings.json` keeps the skills of the other adapters away from the agent:

- `superpowers`: the plugin is disabled in `enabledPlugins`, because its hook and skills affect each
  session. To use the adapter in a repo, also enable the plugin there:

  ```sh
  claude plugin enable superpowers@local-pins --scope local
  ```

  This has no effect in a `nono` sandbox: the launcher passes `~/.claude/settings.json` with
  `--settings`, which wins over the repo's settings.

- `mattpocock`: `skillOverrides` has `user-invocable-only` for the skills that the agent can start
  by itself. You can still type their slash commands. The adapter works with no change, because the
  agent reads the skill files.

Each adapter folder has the same file names:

| File               | Reader                                                                                                               | Required |
| ------------------ | -------------------------------------------------------------------------------------------------------------------- | -------- |
| `phases.toml`      | `watchd config get phases.<phase>`: skill of each phase                                                              | yes      |
| `rules.md`         | the agent, before the entry phase: overrides of other skills and hooks                                               | yes      |
| `execution.md`     | the main session: plan handoff, execution skill of a chain subagent, end of execution, plan workspace, open findings | yes      |
| `progress.sh`      | watchd: `<plan>` prints `N M`, or nothing                                                                            | no       |
| `open-findings.sh` | the main session, for the review subagent                                                                            | no       |

`phases.toml` has these keys: `design`, `diagnose`, `probe`, `spec`, `plan`, `review`, and
`pr-draft`. Each value is a skill name. The `[skills]` table of the watchd config can map each skill
to a wrapper, for example `draft-pr = "mr"`. `watchd config get phases.<phase>` prints the skill
that runs for a phase: the skill of `phases.toml`, resolved with `[skills]`.

If the skills of an adapter have their own review and finish, the adapter turns them off. The skills
of `review` and `pr-draft` stay the only review and PR steps. The main session gets them with
`watchd config get phases.<phase>`.

The `superpowers` adapter also has `workspace.sh`. `open-findings.sh` and `progress.sh` source it to
find a plan's workspace. `*.test.sh` files check the scripts.
