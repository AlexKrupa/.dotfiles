This directory contains the AI configuration: the agent instructions and the skills.

`integrations/claude-code/install.sh` makes symlinks in `~/.claude/` to the files in this directory.
Once they are linked, any change to these files takes effect in Claude Code.

## Sync

Run `integrations/claude-code/install.sh` to create the symlinks and install the plugins. It is safe
to run again. If an integration file, the set of skill folders, the plugin entries of
`~/.claude/settings.json`, the `local-pins` marketplace, or the `main` commit of the kamaji clone
changes, `chezmoi apply` runs each `integrations/*/install.sh`. For each entry, the script prints
one of these statuses:

- `linked`: the link is already correct.
- `relinked`: the script pointed a managed link at the current source.
- `NEW`: the script created the link.
- `local`: a real file is at the target. The script does not change it.
- `removed`: the script removed a stale managed link.
- `installed`: the plugin is already installed.
- `STALE`: the installed copy of a plugin still differs from its source folder after one reinstall.
  The exit code is 1.
- `FAILED`: the script could not add the marketplace, find the plugin folder, or install the plugin.
  The exit code is 1.

Run the script again after you add or rename a skill.

To make Claude Code trust the `/work` worktrees in `~/.herdr/worktrees`, run `claude` in that folder
once and accept the prompt.

At the end, the script runs `integrations/claude-code/install.sh` of the kamaji clone,
`~/src/me/kamaji`. It links the skills of kamaji and installs the `kamaji` plugin. See "Install" and
"Claude Code plugin" of the [kamaji README](https://github.com/AlexKrupa/kamaji#install). Each
installer sources the `install-lib.sh` next to it. The exit code is 1 if either of them failed.

The script makes these links:

- `integrations/claude-code/CLAUDE.md` -> `~/.claude/CLAUDE.md`. This file imports
  `instructions-agents.md`, the global instructions for all projects. It also imports `machine.md`,
  the dotfile rules of this machine. chezmoi generates `machine.md` from a template, using the
  `dotfilesEditable` answer given to `chezmoi init`.
- `skills/*/` and `skills/workflow/*/` -> `~/.claude/skills/`

The script adds each marketplace in `extraKnownMarketplaces`, then installs the plugins set to
`true` in `enabledPlugins` in `~/.claude/settings.json`. It does not install other plugins. The
`local-pins` marketplace is in `~/.claude/local-marketplace/`. If an installed copy of a plugin from
a folder marketplace differs from its source, the script reinstalls it once. It does not remove any
other plugin. To apply a change to a plugin file, run the script and start a new session.

The `superpowers` plugin, used by the workflow adapter of the same name, is off for all repos. To
use the adapter in a repo, copy the config block from `workflow/superpowers/README.md` to the repo's
`.kamaji.toml`, and run `claude plugin enable superpowers@local-pins --scope local` there. This does
not work in a `nono` sandbox, because the launcher passes `~/.claude/settings.json` with
`--settings`, which overrides the repo settings.

The script does not make a symlink for `instructions-chat.md`. Paste it manually into the custom
instructions of an AI chat app.

## Third-party skills

`install-skills.sh <agent>` installs the global third-party skills for one agent with the `skills`
CLI. The script contains the list of these skills. `chezmoi apply` runs it once for each folder in
`integrations/`, on a new machine and whenever the list or the folders change. The folder name is
the agent name in the `skills` CLI.

Some skills are only useful in one kind of repo. The script groups these into sets, for example
`android`. To install a set into a repo, run `install-skills.sh <agent> android` in its main
worktree. The skills go into `.claude/skills/`, and the script adds `.claude/skills/` and
`skills-lock.json` to `.git/info/exclude`. The script links each skill into the existing worktrees.
The herdr worktree-links plugin links both into new worktrees.

To move a skill between the global list and a set, move its line in the script. The global run
removes global copies of skills that belong to a set.

## Layout

The core is `instructions-agents.md`, `skills/`, `workflow/`, `references/`, `bin/`, and
`install-skills.sh`. Apart from the evals and `mine-claude-sessions`, it has no agent-specific text.
To support a new agent, add a folder to `integrations/` here and to `integrations/` in kamaji.

[kamaji](https://github.com/AlexKrupa/kamaji) has its own repo. chezmoi clones it to
`~/src/me/kamaji`. If `main` in the clone has a new commit, `chezmoi apply` rebuilds and reinstalls
kamaji. The clone is only pulled with `--refresh-externals`, which `chezmoi-update-all` uses. To
change kamaji, commit in the clone with git, not with `chezmoi re-add`.

kamaji does not depend on the dotfiles. The dotfiles use only the `kamaji` program, its
configuration, and the `integrations/` and `references/` folders of the clone. Except for the
installer, they do not refer to scripts, libraries, or skills in the clone by path.
`kamaji-boundary.test.sh` here and `standalone.test.sh` in kamaji check this in both directions.

- `integrations/claude-code/` - the Claude Code integration: the installer `install.sh` and
  `CLAUDE.md`, the Claude notes for the skills.
- `integrations/<agent>/agent.sh` of kamaji - the runtime adapter. Agent commands and flags are kept
  only here, in the sandbox start command `start-*` next to it, and in the daemon.
- `skills/<name>/SKILL.md` - one skill per folder. A script that only one skill uses is kept in that
  skill's folder and called from `SKILL.md`.
- `skills/workflow/<name>/SKILL.md` - the skills of the workflow phases. `skills/workflow/` is a
  group folder and not a skill. `interview.md` has the rules these skills share.
- `workflow/` - how the agent works. `workflow.md` describes the method: the sizes, the pipeline
  from the spec to the PR draft, the subagents, and the review. Each adapter folder connects one set
  of workflow skills. See [workflow/README.md](workflow/README.md), which also has the terms.
- kamaji has its own `skills/`. Claude Code finds skills only at one level, so a skill name must be
  unique across all skill folders.
- `skills/<name>/evals/` - the regression evals of a skill, run with headless `claude -p`. Each has
  a `README.md`.
- `bin/` - scripts used by two or more skills, or by a file outside `skills/`. Each has a header
  comment that explains what it does (see [Scripts](#scripts)). To find what calls a script, search
  the skills for its name.
- `bin/ai-workspace.sh` - prints the `~/.ai/` slug of a folder: the repo slug, or the slug of a
  workspace outside git. `instructions-agents.md` and the other skills use it.
- `bin/dotfiles.sh` - the only script that deals with the chezmoi dotfiles. It checks whether
  chezmoi manages a folder, and if so prints a note for the agent. `ai-workspace.sh` and a
  `SessionStart` hook use it.
- `bin/mux.sh` - the pane operations of herdr and Rex. It runs `mux/herdr.sh` in herdr and
  `mux/rex.sh` in Rex. A script that works in both calls `mux.sh` and does not read `HERDR_*` or
  `REX_*`. kamaji has its own `mux.sh` with the agent and worktree operations.
- `bin/git-*.sh` - the git scripts: the diff context, the fold of fixes, the squash, the comparison
  of two PR versions, and the sync of a stack. The skills `git-fixup` and `fix-pr`, and the review
  skills use them.
- `bin/fetch-gitlab-mr.sh` and `bin/gitlab-pipeline.sh` - the GitLab scripts of the skill `gitlab`.
- `bin/git-lib.sh` and `bin/gitlab-lib.sh` - the functions that these scripts share. The scripts
  source them. kamaji has its own `git-lib.sh`.
- `skills/fix-pr/` - how an agent fixes, restacks, and pushes its open PRs. `roles.mine.skill` of
  `~/.config/kamaji/config.toml` has its name, and the `mine` watch uses it.
- `~/src/me/kamaji` - the clone of kamaji: the program `kamaji`, and the scripts and skills that it
  uses.
  - `build.sh` builds the program and installs it to `~/.local/bin/kamaji`.
  - `references/workflow.md` explains to an agent how to follow the kinds and phases in
    `~/.config/kamaji/config.toml`. `instructions-agents.md` and the first prompt of `/work` tell
    the agent to read it. The agent then reads the `rules.md` at the path in
    `workflow.instructions`, and that file links to `workflow/workflow.md`.
  - `kamaji repo-name [<folder>]` prints the name of a git repo. The fish configuration, the evals,
    and the skills that need git use it.
  - `kamaji artifacts-root [<repo-name>]` prints the artifact folder of a repo, `~/.ai/<repo-name>`
    by default. The key `artifacts.root` of the kamaji config sets it.
- `references/` - the rules that two or more skills read by absolute path
  (`~/.config/agents/references/...`). The installers do not make symlinks for them.
- `evals/` - the shared eval code: `harness.py` (run, isolation, timing, common checks),
  `compare.py`, `snapshot.sh`, `fixture-lib.sh`. An eval run loads `instructions-agents.md` and only
  the skills in the `skills` list of `evals.json`. The default list is `skill_name`. The run does
  not load auto memory, MCP servers, or plugins. No new job starts once subscription usage reaches
  80% of the 5-hour limit or 50% of the 7-day limit (`--max-5h`, `--max-7d`). If you run it again
  with the same iteration dir, it only does the runs that are missing or failed.

## Scripts

The skills call the scripts in `bin/` and `skills/<name>/`. The skills of kamaji call the scripts of
kamaji, with the same rules. People do not run these scripts directly, so they have no `--help`,
prompts, or color.

- The header comment is the interface that agents read. It contains the `# Usage:` lines, what the
  script does, what it writes (or "Writes nothing"), the output format, and the exit codes. Update
  it whenever you change the script.
- stdout contains only the result for the caller. Errors go to stderr, with the script name and the
  value that caused the failure. For example: `work-start: agent not ready in pane 3`.
- Output format: a single value is one plain line, for example a path. Flat fields are `key: value`
  lines. Records are JSON, one object per line. `mux.sh` prints TSV records.
- Use exit codes 0 and 1. If a skill needs to tell failures apart, use a code from this shared list:
  2 not found, 3 ambiguous, 4 missing dependency, auth, or multiplexer, 5 network, 6 timeout. In
  these scripts, some codes have a different meaning (for `kamaji`, see the
  [kamaji README](https://github.com/AlexKrupa/kamaji#development)):
  - `skills/draft-ticket/ticket-id-rename.sh`: 2 the branches are pushed, 3 the restack failed.
  - `integrations/claude-code/start-claude` of kamaji: 2 bad arguments.
  - `integrations/claude-code/agent.sh` of kamaji: 2 usage error, 3 the agent has no such action.
  - `install-skills.sh`: 2 no agent name, an unknown set, or not in a main worktree.
- Before a script rewrites commits, it saves a backup ref. On a conflict or a failure, it resets to
  the backup instead of leaving a partial rebase.

## Tests

The scripts need bash 5 or later, for example Homebrew bash. They do not support the macOS
`/bin/bash` 3.2. Exception: `start-claude` and the multiplexer scripts of kamaji use `/bin/bash`
3.2, because the nono policy of `start-claude` passes no `PATH`.

- The tests for a script are in `<script>.test.sh`, in the same folder. Run them with `bash <file>`.
- After a change, run only the tests of the changed scripts, with the default bash.
- `kamaji-boundary.test.sh` is not tied to a script. It searches the live files for paths into the
  kamaji clone, so run it after you add a call to kamaji.
- Each test file uses its own temporary folder, so you can run them in parallel.
- The tests of kamaji are in its [README](https://github.com/AlexKrupa/kamaji#development).

## Editing conventions

- Skills must follow `skills/documenting/SKILL.md` and the writing rules in
  `instructions-agents.md`.
- `SKILL.md` needs YAML frontmatter with `name` and `description`. Without it, Claude Code does not
  load the skill.
