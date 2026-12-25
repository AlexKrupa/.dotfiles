# Workflow

`workflow.md` is the method: the sizes, the pipeline from the spec to the merge, and the other
rules that all adapters share. kamaji tells the agent how to follow the config, in its
`references/workflow.md`. Each folder here is an adapter for one set of workflow skills:

- `ak`: the own skills in `../skills/workflow/`.
- `superpowers`: https://github.com/obra/superpowers, the Claude Code plugin.
- `mattpocock`: https://github.com/mattpocock/skills

The config of kamaji selects the adapter: `workflow.instructions` is the path of the `rules.md` of
one folder, and `[phases.<phase>]` has the skill of each phase. The README of each folder has the
full config block. Put it in the user config `~/.config/kamaji/config.toml` for all repos. To use
another adapter in one repo, put its block in the `.kamaji.toml` of the main worktree.

The skills and hooks of an adapter that you do not use can still affect a session. Turn them off in
the harness. In Claude Code, disable the plugin in `enabledPlugins`, or set `user-invocable-only` in
`skillOverrides` for each skill that the agent can start by itself.

Each adapter folder has the same file names:

| File               | Reader                                                                                                               | Required |
| ------------------ | -------------------------------------------------------------------------------------------------------------------- | -------- |
| `README.md`        | the user: the config block of the adapter                                                                            | yes      |
| `rules.md`         | the agent, before the entry phase: a link to `workflow.md`, and overrides of other skills and hooks                  | yes      |
| `execution.md`     | the main session: plan handoff, execution skill of a chain subagent, end of execution, plan workspace, open findings | yes      |
| `open-findings.sh` | the main session, for the review subagent                                                                            | no       |

The `[skills]` table of the kamaji config can map each skill to a wrapper, for example
`my-pr = "team-pr"`. `kamaji config get phases.<phase>` prints the skill that runs for a phase.

If the skills of an adapter have their own review and finish, the adapter turns them off. The skills
of `review`, `pr-draft`, and `pr` stay the only review and PR steps.

The `superpowers` adapter also has `workspace.sh`. `open-findings.sh` sources it to find a plan's
workspace. `open-findings.test.sh` checks the scripts.

## Terms

The kinds and the phases are those of the config in [ak/README.md](ak/README.md). The other terms,
for example `kind`, `phase`, and `ownership`, are in the glossary of kamaji.

| Term                           | Definition                                                                                                                                                         |
| ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `change`                       | A kind: a feature or a refactor. Entry phase: `design`.                                                                                                            |
| `problem`                      | A kind: a bug, a flaky test, or a failed trunk pipeline. Entry phase: `diagnose`. The diagnosis is the spec.                                                       |
| `question`                     | A kind: a spike. Entry phase: `probe`. It ends with a report.                                                                                                      |
| entry phase                    | The first phase of a kind. It ends with a decision of the size.                                                                                                    |
| `design`, `diagnose`, `probe`  | The entry phases of `change`, `problem`, and `question`: design the change, find the cause, answer the question                                                    |
| interview round                | One agent message of `refine`, `diagnose`, or `probe` with decision statements                                                                                     |
| decision statement             | One numbered item of an interview round: what the agent will do, a short reason, and alternatives with letters                                                     |
| `spec`, `plan`                 | The phases after a spec file or a plan file is the newest artifact                                                                                                 |
| `implement`                    | The phase while the code is written                                                                                                                                |
| `review`, `pr-draft`, `report` | The phases of the newest artifact: a review, a PR draft, or a report                                                                                               |
| `pr`                           | A PR is open. It never shows as a phase: kamaji shows `watching` or `stopped`.                                                                                     |
| `merge`                        | The work gets into the trunk: on the forge, or by the agent if the list has no `pr`. Then kamaji shows `done`.                                                     |
| size                           | How much process the work gets: `trivial`, `bounded`, or `architectural`. The entry phase decides it.                                                              |
| `trivial`                      | A size with no spec                                                                                                                                                |
| `bounded`                      | A size with a spec and no plan                                                                                                                                     |
| `architectural`                | A size with a spec and a plan                                                                                                                                      |
| main session                   | The session of a work that talks to the user and starts the subagents                                                                                              |
| subagent                       | A session that the main session starts with a fresh context for one part of the work. It reports to the main session.                                              |
| chain                          | A sequence of plan tasks that depend on each other. One subagent implements one chain. A bounded spec is one chain.                                                |
| adapter                        | The folder `<adapter>/` here that connects one set of workflow skills, from a plugin or own. `workflow.instructions` of the config has the path of its `rules.md`. |
