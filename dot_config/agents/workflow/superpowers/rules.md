# Rules of the superpowers adapter

These rules override the Superpowers skills from the entry phase to the end of the work.

Before the entry phase, also read `../workflow.md`, relative to this file. It is the method: the
sizes, the pipeline, and the rules for each phase.

- Do not pick a mattpocock skill for a workflow phase: `grill-with-docs`, `domain-modeling`,
  `diagnosing-bugs`, `research`, `to-spec`, `to-tickets`, `implement`, `implement-spec`, `tdd`,
  `codebase-design`. If I name one, use it.
- The design rule of "Workflow" in the user instructions overrides the
  `superpowers:using-superpowers` and `superpowers:brainstorming` skills.
- The pipeline overrides the spec review gate and the "No spec file" rule of
  `superpowers:brainstorming`.
- The review and the PR draft of the pipeline replace `superpowers:finishing-a-development-branch`.
- Specs and plans go to `<artifacts>/`, not to `docs/superpowers/{plans,specs}/`.
- Stacks:
  - If I ask for a stack, the plan has one. Else it has one branch. If the change is large and has
    clear split points, suggest a stack in the design. I decide.
  - A stacked plan has a `## Branches` section. One line for each branch, bottom first:
    `- <branch name>: tasks <first>-<last>`.
  - The first task of each branch starts with `git-spice branch create <name> --no-prompt`.
