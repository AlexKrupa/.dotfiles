@~/.config/agents/instructions-agents.md

@~/.config/agents/machine.md

# Claude Code notes for the skills

## work

Claude Code loads each slash command that comes after `/work` as a skill in this session. It removes
the skill names from `$ARGUMENTS`. If this turn loaded other skills next to `/work`:

1. Write their names first in the prompt of each work, as in the `<command-name>` tags, in the same
   order. Put them on one line with spaces between them, for example `/plugin:skill-a /skill-b`.
2. Write the task text of the work (`/work`, step 7) on the same line.
3. Do not run these skills in this session. They are for the new agent.

In here mode there is no new agent: use these skills in this session, inside the phases of the
workflow.

## Mining

The local agent instruction file of the repo is `CLAUDE.local.md`.

## Markdown line length

A hook formats each changed Markdown file and wraps its prose at 100 characters, at the end of the
turn and before a commit. Do not check or fix the line length yourself, and do not report it.
