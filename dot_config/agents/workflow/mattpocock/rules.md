# Rules of the mattpocock adapter

These rules override the mattpocock skills (https://github.com/mattpocock/skills) from the entry
phase to the end of the work.

Before the entry phase, also read `../workflow.md`, relative to this file. It is the method: the
sizes, the pipeline, and the rules for each phase.

- Ignore the Superpowers skills and the Superpowers SessionStart hook.
- If the Skill tool refuses or does not find a skill, because of `disable-model-invocation` or
  `skillOverrides`, read and follow the skill's `SKILL.md` in the agent tool's skills folder. In
  Claude Code, the folder is `~/.claude/skills/<name>/`.
- There is no issue tracker. Do not run `/setup-matt-pocock-skills`. "Publish to the issue tracker"
  means: save the file in `<artifacts>/`.
  - `to-spec`: `specs/`
  - `to-tickets`: `plans/`
  - `research`: `reports/YYYY-MM-DD-<topic>.md`. This file is the report of a `question` work.
- `to-spec`:
  - Bounded size: the short spec of the pipeline (goal, approach, files, tests).
  - Architectural size: the template of `to-spec`.
  - Agree on the test seams in the design, not after it.
- `to-tickets`:
  - One plan file, not one file per ticket. The plan starts with a `**Spec:** <spec path>` line.
    Each ticket is a section:

    ```markdown
    **Spec:** <spec path>

    ### Task <N>: <title>

    **Blocked by:** <task numbers, or None> **Status:** ready-for-agent

    <what it delivers, acceptance criteria>
    ```

  - Do not quiz the user: the pipeline has no plan review.
  - End with "Plan complete and saved to `<path>`".
- `GLOSSARY.md` and ADRs: if the repo has `GLOSSARY.md` or `docs/adr/`, write them in the repo.
  Else, write `<artifacts>/GLOSSARY.md` and `<artifacts>/adr/`, and read them from there.
- Stacks:
  - If I ask for a stack, the plan has one. Else it has one branch. If the change is large and has
    clear split points, suggest a stack in the design. I decide.
  - A stacked plan has a `## Branches` section. One line for each branch, bottom first:
    `- <branch name>: tasks <first>-<last>`.
  - The first task of each branch starts with `git-spice branch create <name> --no-prompt`.
