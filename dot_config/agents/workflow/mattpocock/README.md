# mattpocock

The skills are from https://github.com/mattpocock/skills.

| File           | Content                                                                         |
| -------------- | ------------------------------------------------------------------------------- |
| `rules.md`     | The rules that the agent reads before the entry phase: `workflow.instructions`  |
| `execution.md` | How the main session hands off the plan, runs the tasks, and ends the execution |

Configuration, in `~/.config/kamaji/config.toml` or in `.kamaji.toml` of a repo. The skills of
`review` and `pr-draft` are not part of the adapter: write the names of your own skills.

```toml
[workflow]
instructions = "~/.config/agents/workflow/mattpocock/rules.md"
theirs = ["review"]

[kinds]
change = ["design", "spec", "plan", "implement", "review", "pr-draft", "pr", "merge"]
problem = ["diagnose", "spec", "plan", "implement", "review", "pr-draft", "pr", "merge"]
question = ["probe", "implement", "report"]

[phases.design]
skill = "grill-with-docs"
approval = true

[phases.diagnose]
skill = "diagnosing-bugs"
approval = true

[phases.probe]
skill = "research"

[phases.spec]
skill = "to-spec"
folder = "specs"
keep_after_end = true

[phases.plan]
skill = "to-tickets"
folder = "plans"
newest_only = true
keep_after_end = true
task = '^### Task '
done_task = '\*\*Status:\*\* done *$'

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
skill = "research"
folder = "reports"
keep_after_end = true

[artifacts.ticket-draft]
folder = "tickets"
```

`pr` has no skill, so you open the PR yourself. With a skill, the agent opens it. In a repo with no
PRs, set the lists in `.kamaji.toml` without `pr-draft` and `pr`: the agent then merges the work
into the trunk and pushes it.

The task counter counts the `### Task` headings of the plan and the `**Status:** done` ends of their
lines. `rules.md` tells `to-tickets` to write both.
