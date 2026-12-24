# Rules of the ak adapter

Before the entry phase, also read `../workflow.md`, relative to this file. It is the method: the
sizes, the pipeline, and the rules for each phase.

- The skills are in `../../skills/workflow/<name>/SKILL.md`, relative to this file. The Skill tool
  refuses them because of `disable-model-invocation`: read the file and follow it.
- Run each phase yourself. Do not tell the user to call a skill.
- Ignore the Superpowers skills, the Superpowers SessionStart hook, and the mattpocock skills:
  `grill-with-docs`, `domain-modeling`, `diagnosing-bugs`, `research`, `to-spec`, `to-tickets`,
  `implement`, `implement-spec`, `tdd`, `codebase-design`. If I name one, use it.
- `diagnose` saves the spec of a problem. `refine` saves the spec of a change.
- Architectural size: write the plan with the skill of the `plan` phase.
- The subagent of each chain follows `develop`, in the bounded and the architectural size. The main
  session does the rest of the pipeline.
