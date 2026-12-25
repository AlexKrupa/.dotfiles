# superpowers

The skills are from https://github.com/obra/superpowers, the Claude Code plugin.

| File               | Content                                                                             |
| ------------------ | ----------------------------------------------------------------------------------- |
| `rules.md`         | The rules that the agent reads before the entry phase: `workflow.instructions`      |
| `execution.md`     | How the main session hands off the plan, runs the tasks, and ends the execution     |
| `open-findings.sh` | Prints the open findings of a plan for the review subagent. It uses `workspace.sh`. |

Configuration, in `~/.config/kamaji/config.toml` or in `.kamaji.toml` of a repo. The skills of
`review` and `pr-draft` are not part of the adapter: write the names of your own skills.

```toml
[workflow]
instructions = "~/.config/agents/workflow/superpowers/rules.md"
theirs = ["review"]

[kinds]
change = ["design", "spec", "plan", "implement", "review", "pr-draft", "pr", "merge"]
problem = ["diagnose", "spec", "plan", "implement", "review", "pr-draft", "pr", "merge"]
question = ["probe", "implement", "report"]

[phases.design]
skill = "superpowers:brainstorming"
approval = true

[phases.diagnose]
skill = "superpowers:systematic-debugging"
approval = true

[phases.probe]
skill = "superpowers:brainstorming"

[phases.spec]
skill = "superpowers:brainstorming"
folder = "specs"
keep_after_end = true

[phases.plan]
skill = "superpowers:writing-plans"
folder = "plans"
newest_only = true
keep_after_end = true

[phases.implement]
starts_on = "commit"

[phases.review]
skill = "review-me"
folder = "reviews"
newest_only = true
pr_file = "*-pr-{number}-*.md"

[phases.pr-draft]
skill = "draft-pr"
folder = "prs"
scope = "branch"
newest_only = true
approval = true

[phases.pr]

[phases.merge]

[phases.report]
skill = "superpowers:brainstorming"
folder = "reports"
keep_after_end = true

[artifacts.ticket-draft]
folder = "tickets"
```

`pr` has no skill, so you open the PR yourself. With a skill, the agent opens it. In a repo with no
PRs, set the lists in `.kamaji.toml` without `pr-draft` and `pr`: the agent then merges the work
into the trunk and pushes it.

There is no task counter: Superpowers keeps the progress in a different file. A config file in a
project merges with the user config for each key. If the user config has a counter for `plan`, turn
it off in the project file: set `task` and `done_task` to `'^\b$'`, which matches no line.
