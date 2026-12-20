This directory contains the AI configuration: the agent instructions and the skills.

`integrations/claude-code/install.sh` makes symlinks in `~/.claude/` to the files in this directory.
After a sync, a change to these files changes the live behavior of Claude Code.

## Sync

Start `integrations/claude-code/install.sh` to create the symlinks and install the plugins, or to
do it again. You can start it again with no risk. If an integration file, the set of skill folders,
the plugin entries of `~/.claude/settings.json`, or the `local-pins` marketplace changes,
`chezmoi apply` runs each `integrations/*/install.sh`. For each entry, the script shows one of
these statuses:

- `linked`: the link is already correct.
- `relinked`: the script moved a managed link to the current source.
- `NEW`: the script created the link.
- `local`: a real file is at the target. The script does not change it.
- `removed`: the script removed a stale managed link.
- `installed`: the plugin is already installed.
- `STALE`: the installed copy of a plugin differs from its source folder, also after one
  reinstall. The exit code is 1.
- `FAILED`: the script did not add the marketplace, find the plugin folder, or install the
  plugin. The exit code is 1.

After you add or rename a skill, start the script again.

Claude Code trusts `~/.herdr/worktrees`, the worktrees of `/work`, after you run `claude` in that
folder one time and accept the prompt.

The script makes these links:

- `integrations/claude-code/CLAUDE.md` -> `~/.claude/CLAUDE.md`. This file imports
  `instructions-agents.md`, the global instructions for all projects. It also imports
  `machine.md`, the dotfile rules of this machine. chezmoi makes `machine.md` from a template, with
  the `dotfilesEditable` answer of `chezmoi init`.
- `skills/*/` and `skills/workflow/*/` -> `~/.claude/skills/`

The script installs the plugins that have the value `true` in `enabledPlugins` of
`~/.claude/settings.json`. Before that, it adds each marketplace of `extraKnownMarketplaces`. It
does not install other plugins. The `local-pins` marketplace is in `~/.claude/local-marketplace/`.
Its `watchd` plugin is a symlink to `watchd/integrations/claude-code/`. The plugin has no `version`,
and its command hooks run the live `wait.sh` and `context.sh`. Its hooks module `hooks/band.tsx`
draws the watch view in a band above the prompt. If the installed plugin is a copy that
differs from the source, the script uninstalls it and installs it again, one time. It removes no
other plugin. A change to these scripts applies at the next session start. A change to a different plugin file applies
at the next session start after the next run of the script.

The script does not make a symlink for `instructions-chat.md`. You paste it manually into the custom
instructions of an AI chat app.

## Third-party skills

`install-skills.sh <agent>` installs the global third-party skills for one agent with the `skills`
CLI. The script contains the list of these skills. When the list or the set of folders in
`integrations/` changes, `chezmoi apply` runs it one time for each folder in `integrations/`. The
folder name is the `skills` CLI agent name. The first apply on a new machine also runs it.

Some skills are only useful in one kind of repo. The script keeps them in a set, for example
`android`. To install a set into a repo, run `install-skills.sh <agent> android` in its main
worktree. The skills go into `.claude/skills/`, and the script adds `.claude/skills/` and
`skills-lock.json` to `.git/info/exclude`. The script links each skill into the existing worktrees.
The herdr worktree-links plugin links both into new worktrees.

To move a skill between global and a set, move its line in the script. The global run removes the
global copies of the skills of a set.

## Layout

The core is `instructions-agents.md`, `skills/`, `references/`, `bin/`, and `install-skills.sh`. It
has no agent-specific text, except the evals and `mine-claude-sessions`. A new agent is one new
folder in `integrations/`.

- `GLOSSARY.md` - the terms of watchd, its skills, and its integrations
- `integrations/claude-code/` - the Claude Code integration: the installer `install.sh` and
  `CLAUDE.md`, the Claude notes for the skills.
- `integrations/<agent>/agent.sh` - the runtime adapter. In the core, it is the only place with the
  commands and flags of an agent. The sandbox start command `start-*` of the integration and
  the daemon also have them.
- `skills/<name>/SKILL.md` - one skill for each folder. If only one skill uses a script, the script
  is in the folder of that skill, and `SKILL.md` calls it.
- `skills/workflow/<name>/SKILL.md` - the skills of the `ak` workflow adapter. This is the only
  group folder. Claude Code finds skills only at one level, so the links have no group folder, and
  a skill name must be unique across both folders. `interview.md` has the rules that three of these
  skills share.
- `skills/<name>/evals/` - the regression evals of a skill. You start them with headless
  `claude -p`. Each has a `README.md`.
- `bin/` - the scripts that two or more skills use, or that a file outside `skills/` uses. Each
  script has a header comment about what it does (see [Scripts](#scripts)). To find the callers of
  a script, search the skills for the script name.
- `bin/git-lib.sh`, `bin/gitlab-lib.sh` - the shared functions of the git scripts and of the
  GitLab scripts. The scripts source these files.
- `bin/agent-lib.sh` - finds the harness of a pane or of the only adapter, and the `agent.sh`
  adapter of that harness. The scripts that send agent actions source it.
- `bin/mux.sh` - the multiplexer interface. It runs `bin/mux/herdr.sh` in herdr and
  `bin/mux/rex.sh` in Rex. Only these backends call `herdr` or `rex`. The other scripts call
  `mux.sh` and do not read `HERDR_*` or `REX_*`.
- `bin/repo-slug.sh` - gives the `~/.ai/<repo-name>/` slug of a git repo. watchd, the fish
  configuration, and the skills that need git use it.
- `bin/ai-workspace.sh` - gives the `~/.ai/` slug of a folder: the repo slug, or the slug of a
  workspace outside git. `instructions-agents.md` and the other skills use it.
- `bin/dotfiles.sh` - the only script that knows about the chezmoi dotfiles. It tells if chezmoi
  manages a folder, and prints a note for the agent there. `ai-workspace.sh` and a `SessionStart`
  hook use it.
- `watchd/` - one Rust program, `watchd`, with the daemon (one process for each user), the forge
  checks, and the client commands. `watchd/build.sh` builds it and installs it to
  `~/.local/bin/watchd`. The skills and the watch rules use it.
  `watchd/integrations/` has the Claude Code plugin, the herdr plugin, and the Rex watch pane.
- `workflow/workflow.md` - the workflow rules: kinds, phases, sizes, and the pipeline from the spec
  to the PR draft. `instructions-agents.md` and the first prompt of `/work` tell the agent to read
  it.
- `workflow/` - one adapter folder for each set of workflow skills (`workflow/ak/`,
  `workflow/superpowers/`, `workflow/mattpocock/`). The adapter has the skill of each phase
  (`phases.toml`), the overrides of the skills (`rules.md`), the execution skill of the
  implementation subagents (`execution.md`), and optional scripts for the plan progress
  (`progress.sh`) and the open findings (`open-findings.sh`). The `workflow.adapter` key of the
  watchd config has the name of the active folder. See `workflow/README.md`.
- `bin/watch/watch-lib.sh` - the sleep, wake, and network rules of `skills/hub/hub-retry.sh`.
- `references/` - the rules that two or more skills read by absolute path
  (`~/.config/agents/references/...`). The installers do not make symlinks for them.
- `references/watch/` - the watch rules. `common.md` contains the shared rules. A forge file
  (`gitlab.md`) contains the commands of a forge. Each watch role has one role file with its
  events and actions.
- `evals/` - the shared eval code: `harness.py` (run, isolation, timing, common checks),
  `compare.py`, `snapshot.sh`, `fixture-lib.sh`. An eval run loads `instructions-agents.md` and
  only the skills in the `skills` list of `evals.json`. The default list is `skill_name`. The run
  does not load auto memory, MCP servers, or plugins. No job starts at 80% 5-hour or 50% 7-day
  subscription usage (`--max-5h`, `--max-7d`). A second call with the same iteration dir runs only
  the runs that are missing or ended in an error.

## Scripts

The skills call the scripts in `bin/` and `skills/<name>/`. Because persons do not start these
scripts, the scripts have no `--help`, no prompts, and no color.

- The header comment is the interface. It contains the `# Usage:` lines, the function of the
  script, the data that it writes (or "Writes nothing"), the output format, and the exit codes.
  Agents read the header. When you change the script, also change the header.
- stdout contains only the result for the caller. The script writes errors to stderr, with the
  script name and the value that failed. For example: `work-start: agent not ready in pane 3`.
- Output format: a single value is one plain line, for example a path. Flat fields are
  `key: value` lines. Records are JSON, with one object on each line. `bin/mux.sh` prints TSV
  records.
- The exit codes are 0 and 1. If a skill must act on a different code, use a code from the shared
  list: 2 not found, 3 ambiguous, 4 missing dependency, auth, or multiplexer, 5 network, 6 timeout.
  These scripts give some codes a different meaning:
  - `watchd check`: 4 network, 5 permanent error.
  - `skills/draft-ticket/ticket-id-rename.sh`: 2 the branches are pushed, 3 the restack failed.
  - `integrations/claude-code/start-claude`: 2 bad arguments.
  - `integrations/claude-code/agent.sh`: 2 usage error, 3 the agent has no such action.
  - `install-skills.sh`: 2 no agent name, an unknown set, or not in a main worktree.
  - `watchd/integrations/claude-code/wait.sh`: 2 wake Claude (the `asyncRewake` code).
- Before a script rewrites commits, it saves a backup ref. If a conflict or a failure occurs, the
  script resets to the backup and does not leave a partial rebase.

## Tests

The scripts in `bin/` and `skills/` need bash 5 or later, for example Homebrew bash. They do not
support the macOS `/bin/bash` 3.2. Exception: `bin/mux.sh`, `bin/mux/*.sh` and
`integrations/claude-code/start-claude` use `/bin/bash` 3.2, because the nono policy of
`start-claude` passes no `PATH`.

- The test file of a script is `<script>.test.sh`, in the same folder. Start it with
  `bash <file>`.
- After a change, do only the tests of the changed scripts. Use the default bash.
- Each test file uses its own temporary folder. Start independent test files at the same time.
- The tests of `watchd` are `cargo` tests: the unit tests in `watchd/src/`, the forge and daemon
  tests in `watchd/tests/`. Start them with `watchd/test.sh`, which starts all test binaries at the
  same time and takes about 45 seconds. A test binary starts one test daemon at a time.

## Editing conventions

- The content of a skill must obey `skills/documenting/SKILL.md` (rules against AI writing tropes)
  and the reply style in `instructions-agents.md`.
- The `SKILL.md` of a skill must have YAML frontmatter with `name` and `description`. Without it,
  Claude Code does not load the skill.
