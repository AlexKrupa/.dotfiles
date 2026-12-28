@~/.config/agents/instructions-agents.md

@~/.config/agents/machine.md

# Claude Code notes for the skills

## work

Claude Code loads each slash command after `/work` as a skill in this session and removes the skill
names from `$ARGUMENTS`. If this turn loaded other skills along with `/work`:

1. Start the prompt of each work with their names, in the same order and written as in the
   `<command-name>` tags. Put them on one line separated by spaces, for example
   `/plugin:skill-a /skill-b`.
2. Continue on the same line with the task text of the work (`/work`, step 7).
3. Do not run these skills in this session, because they are meant for the new agent.

In `here` mode there is no new agent, so use these skills in this session, within the workflow
phases.

## Mining

The repo's local agent instruction file is `CLAUDE.local.md`.

## Markdown line length

A hook formats changed Markdown files and wraps prose at 100 characters, at the end of each turn and
before each commit. Do not check, fix, or report line length yourself.
