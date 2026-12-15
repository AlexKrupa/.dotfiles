# Rules of the ak adapter

- The skills are in `~/.config/agents/skills/workflow/<name>/SKILL.md`. The Skill tool refuses them
  because of `disable-model-invocation`: read the file and follow it.
- Run each phase yourself. Do not tell the user to call a skill.
- Ignore the Superpowers skills, the Superpowers SessionStart hook, and the mattpocock skills:
  `grill-with-docs`, `domain-modeling`, `diagnosing-bugs`, `research`, `to-spec`, `to-tickets`,
  `implement`, `implement-spec`, `tdd`, `codebase-design`. If I name one, use it.
- `diagnose` saves the spec of a problem. `refine` saves the spec of a change.
- Bounded size: implement the spec with `develop`, then do the review handoff of the pipeline.
- Architectural size: write the plan with `breakdown`, then follow `exec`. It runs `develop`.
