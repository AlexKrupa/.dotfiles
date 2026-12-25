This directory contains the AI configuration: the agent instructions and the skills.

`integrations/claude-code/install.sh` makes symlinks in `~/.claude/` to the files in this directory.
After a sync, a change to these files changes the live behavior of Claude Code.

## Sync

Start `integrations/claude-code/install.sh` to create the symlinks and install the plugins, or to do
it again. You can start it again with no risk. If an integration file, the set of skill folders, the
plugin entries of `~/.claude/settings.json`, the `local-pins` marketplace, or the `main` commit of
the watchd clone changes, `chezmoi apply` runs each `integrations/*/install.sh`. For each entry, the
script shows one of these statuses:

- `linked`: the link is already correct.
- `relinked`: the script moved a managed link to the current source.
- `NEW`: the script created the link.
- `local`: a real file is at the target. The script does not change it.
- `removed`: the script removed a stale managed link.
- `installed`: the plugin is already installed.
- `STALE`: the installed copy of a plugin differs from its source folder, also after one reinstall.
  The exit code is 1.
- `FAILED`: the script did not add the marketplace, find the plugin folder, or install the plugin.
  The exit code is 1.

After you add or rename a skill, start the script again.

Claude Code trusts `~/.herdr/worktrees`, the worktrees of `/work`, after you run `claude` in that
folder one time and accept the prompt.

At the end, the script runs `integrations/claude-code/install.sh` of the watchd clone,
`~/src/me/watchd`. It links the skills of watchd and installs the `watchd` plugin. See "Install" and
"Claude Code plugin" of the [watchd README](https://github.com/AlexKrupa/watchd#install). Each
installer sources the `install-lib.sh` next to it. The exit code is 1 if one of them failed.

The script makes these links:

- `integrations/claude-code/CLAUDE.md` -> `~/.claude/CLAUDE.md`. This file imports
  `instructions-agents.md`, the global instructions for all projects. It also imports `machine.md`,
  the dotfile rules of this machine. chezmoi makes `machine.md` from a template, with the
  `dotfilesEditable` answer of `chezmoi init`.
- `skills/*/` and `skills/workflow/*/` -> `~/.claude/skills/`

The script installs the plugins that have the value `true` in `enabledPlugins` of
`~/.claude/settings.json`. Before that, it adds each marketplace of `extraKnownMarketplaces`. It
does not install other plugins. The `local-pins` marketplace is in `~/.claude/local-marketplace/`.
If an installed plugin of a folder marketplace is a copy that differs from the source, the script
uninstalls it and installs it again, one time. It removes no other plugin. A change to a plugin file
applies at the next session start after the next run of the script.

The `superpowers` plugin of the workflow adapter with the same name is off for all repos. To use the
adapter in a repo, put the config block of `workflow/superpowers/README.md` in its `.watchd.toml`,
and run `claude plugin enable superpowers@local-pins --scope local` there. This has no effect in a
`nono` sandbox: the launcher passes `~/.claude/settings.json` with `--settings`, which wins over the
settings of the repo.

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

The core is `instructions-agents.md`, `skills/`, `workflow/`, `references/`, `bin/`, and
`install-skills.sh`. It has no agent-specific text, except the evals and `mine-claude-sessions`. A
new agent is one new folder in `integrations/` and one in `integrations/` of watchd.

[watchd](https://github.com/AlexKrupa/watchd) has its own repo. chezmoi clones it to
`~/src/me/watchd`. If `main` of the clone has a new commit, `chezmoi apply` builds and installs
watchd again. Only `--refresh-externals` pulls the clone, and `chezmoi-update-all` uses it. Change
watchd with git commits in the clone, not with `chezmoi re-add`.

watchd depends on no file of the dotfiles. The dotfiles use only the program `watchd`, its
configuration, and the folders `integrations/` and `references/` of the clone. They use no script,
library, or skill of the clone by its path. Only the installer does. `watchd-boundary.test.sh` here
and `standalone.test.sh` of watchd test the two directions.

- `integrations/claude-code/` - the Claude Code integration: the installer `install.sh` and
  `CLAUDE.md`, the Claude notes for the skills.
- `integrations/<agent>/agent.sh` of watchd - the runtime adapter. It is the only place with the
  commands and flags of an agent, except the sandbox start command `start-*` next to it and the
  daemon.
- `skills/<name>/SKILL.md` - one skill for each folder. If only one skill uses a script, the script
  is in the folder of that skill, and `SKILL.md` calls it.
- `skills/workflow/<name>/SKILL.md` - the skills of the workflow phases. `skills/workflow/` is a
  group folder and not a skill. `interview.md` has the rules that these skills share.
- `workflow/` - how the agent works. `workflow.md` is the method: the sizes, the pipeline from the
  spec to the PR draft, the subagents, and the review. Each adapter folder connects one set of
  workflow skills. See [workflow/README.md](workflow/README.md), which also has the terms.
- watchd has its own `skills/`. Claude Code finds skills only at one level, so a skill name must be
  unique across all skill folders.
- `skills/<name>/evals/` - the regression evals of a skill. You start them with headless
  `claude -p`. Each has a `README.md`.
- `bin/` - the scripts that two or more skills use, or that a file outside `skills/` uses. Each
  script has a header comment about what it does (see [Scripts](#scripts)). To find the callers of a
  script, search the skills for the script name.
- `bin/ai-workspace.sh` - gives the `~/.ai/` slug of a folder: the repo slug, or the slug of a
  workspace outside git. `instructions-agents.md` and the other skills use it.
- `bin/dotfiles.sh` - the only script that knows about the chezmoi dotfiles. It tells if chezmoi
  manages a folder, and prints a note for the agent there. `ai-workspace.sh` and a `SessionStart`
  hook use it.
- `bin/mux.sh` - the pane operations of herdr and Rex. It runs `mux/herdr.sh` in herdr and
  `mux/rex.sh` in Rex. A script that works in both calls `mux.sh` and does not read `HERDR_*` or
  `REX_*`. watchd has its own `mux.sh` with the agent and worktree operations.
- `bin/git-*.sh` - the git scripts: the diff context, the fold of fixes, the squash, the comparison
  of two PR versions, and the sync of a stack. The skills `git-fixup` and `fix-pr`, and the review
  skills use them.
- `bin/fetch-gitlab-mr.sh` and `bin/gitlab-pipeline.sh` - the GitLab scripts of the skill `gitlab`.
- `bin/git-lib.sh` and `bin/gitlab-lib.sh` - the functions that these scripts share. The scripts
  source them. watchd has its own `git-lib.sh`.
- `skills/fix-pr/` - how an agent fixes, restacks, and pushes its open PRs. `roles.mine.skill` of
  `~/.config/watchd/config.toml` has its name, and the `mine` watch uses it.
- `~/src/me/watchd` - the clone of watchd: the program `watchd`, and the scripts and skills that it
  uses.
  - `build.sh` builds the program and installs it to `~/.local/bin/watchd`.
  - `references/workflow.md` tells an agent how to follow the kinds and the phases of
    `~/.config/watchd/config.toml`. `instructions-agents.md` and the first prompt of `/work` tell
    the agent to read it. The agent then reads the `rules.md` at the path in
    `workflow.instructions`, and that file links to `workflow/workflow.md`.
  - `watchd repo-name [<folder>]` prints the name of a git repo. The fish configuration, the evals,
    and the skills that need git use it.
  - `watchd artifacts-root [<repo-name>]` prints the artifact folder of a repo, `~/.ai/<repo-name>`
    by default. The key `artifacts.root` of the watchd config sets it.
- `references/` - the rules that two or more skills read by absolute path
  (`~/.config/agents/references/...`). The installers do not make symlinks for them.
- `evals/` - the shared eval code: `harness.py` (run, isolation, timing, common checks),
  `compare.py`, `snapshot.sh`, `fixture-lib.sh`. An eval run loads `instructions-agents.md` and only
  the skills in the `skills` list of `evals.json`. The default list is `skill_name`. The run does
  not load auto memory, MCP servers, or plugins. No job starts at 80% 5-hour or 50% 7-day
  subscription usage (`--max-5h`, `--max-7d`). A second call with the same iteration dir runs only
  the runs that are missing or ended in an error.

## Scripts

The skills call the scripts in `bin/` and `skills/<name>/`. The skills of watchd call the scripts of
watchd, with the same rules. Because persons do not start these scripts, the scripts have no
`--help`, no prompts, and no color.

- The header comment is the interface. It contains the `# Usage:` lines, the function of the script,
  the data that it writes (or "Writes nothing"), the output format, and the exit codes. Agents read
  the header. When you change the script, also change the header.
- stdout contains only the result for the caller. The script writes errors to stderr, with the
  script name and the value that failed. For example: `work-start: agent not ready in pane 3`.
- Output format: a single value is one plain line, for example a path. Flat fields are `key: value`
  lines. Records are JSON, with one object on each line. `mux.sh` prints TSV records.
- The exit codes are 0 and 1. If a skill must act on a different code, use a code from the shared
  list: 2 not found, 3 ambiguous, 4 missing dependency, auth, or multiplexer, 5 network, 6 timeout.
  These scripts give some codes a different meaning (for `watchd`, see the
  [watchd README](https://github.com/AlexKrupa/watchd#development)):
  - `skills/draft-ticket/ticket-id-rename.sh`: 2 the branches are pushed, 3 the restack failed.
  - `integrations/claude-code/start-claude` of watchd: 2 bad arguments.
  - `integrations/claude-code/agent.sh` of watchd: 2 usage error, 3 the agent has no such action.
  - `install-skills.sh`: 2 no agent name, an unknown set, or not in a main worktree.
- Before a script rewrites commits, it saves a backup ref. If a conflict or a failure occurs, the
  script resets to the backup and does not leave a partial rebase.

## Tests

The scripts need bash 5 or later, for example Homebrew bash. They do not support the macOS
`/bin/bash` 3.2. Exception: `start-claude` and the multiplexer scripts of watchd use `/bin/bash`
3.2, because the nono policy of `start-claude` passes no `PATH`.

- The test file of a script is `<script>.test.sh`, in the same folder. Start it with `bash <file>`.
- After a change, do only the tests of the changed scripts. Use the default bash.
- `watchd-boundary.test.sh` has no script. It searches the live files for a path into the clone of
  watchd, so start it after you add a call to watchd.
- Each test file uses its own temporary folder. Start independent test files at the same time.
- The tests of watchd are in its [README](https://github.com/AlexKrupa/watchd#development).

## Editing conventions

- The content of a skill must obey `skills/documenting/SKILL.md` (rules against AI writing tropes)
  and the reply style in `instructions-agents.md`.
- The `SKILL.md` of a skill must have YAML frontmatter with `name` and `description`. Without it,
  Claude Code does not load the skill.
