# Rules of the superpowers adapter

These rules override the Superpowers skills from the entry phase to the end of the work.

Before the entry phase, also read `../workflow.md`, relative to this file. It describes the method:
the sizes, the pipeline, and the rules for each phase.

- Do not use these mattpocock skills for workflow phases: `grill-with-docs`, `domain-modeling`,
  `diagnosing-bugs`, `research`, `to-spec`, `to-tickets`, `implement`, `implement-spec`, `tdd`,
  `codebase-design`. If I ask for one by name, use it.
- The design rule of "Workflow" in the user instructions overrides the
  `superpowers:using-superpowers` and `superpowers:brainstorming` skills.
- The pipeline overrides the spec review gate and the "No spec file" rule of
  `superpowers:brainstorming`.
- The review and the PR draft of the pipeline replace `superpowers:finishing-a-development-branch`.
- Specs and plans go to `<artifacts>/`, not to `docs/superpowers/{plans,specs}/`.
- Stacks:
  - Plan a stack only if I ask for one. Otherwise, use a single branch. If the change is large and
    has clear split points, suggest a stack during the design. I decide.
  - A stacked plan has a `## Branches` section with one line for each branch, bottom first:
    `- <branch name>: tasks <first>-<last>`.
  - The first task of each branch starts with `git-spice branch create <name> --no-prompt`.
