---
name: deslop
argument-hint: "[reply | uncommitted | staged | path... | target] (none: branch) [parent <ref>]"
description:
  Use when an agent wrote prose that ignores the writing rules - docs, code comments, docstrings,
  and commit messages on the current branch, in uncommitted or staged changes, or in a part of the
  code that the user names, that contain AI slop, filler, banned words, marketing diction, or very
  long comments. Also use for any file or pasted text, also outside a git repo. Also use to fix
  the wording of the assistant's last reply.
  Triggers on "deslop", "deslop that", "deslop your reply", "deslop my uncommitted changes",
  "deslop the README intro", "clean up the writing", "fix the wording on this branch".
allowed-tools:
  - Bash(~/.config/agents/bin/git-diff-context.sh *)
  - Bash(${CLAUDE_SKILL_DIR}/git-reword-fixup.sh *)
  - Bash(~/.config/agents/bin/git-absorb-fixes.sh *)
  - Bash(~/.config/agents/bin/git-squash-fixups.sh *)
---

# deslop

This skill applies the writing rules from the instructions to prose written by an agent. In branch
and path mode, `git absorb` turns the file edits into fixups for the commits they came from, and
commit messages get `amend!` commits. Then `git-squash-fixups.sh` squashes them without asking. In
the working-tree modes, it writes the edits to the working tree. In file mode, it edits the files in
place and uses no git.

## Rules source - read, do not recall

Open these files at the start of **every** run, before you edit anything. Use the file read tool,
not a shell command:

- `~/.config/agents/instructions-agents.md` - the `## Written communication` section. It covers
  simple language, banned words, and formatting.
- `~/.config/agents/skills/documenting/SKILL.md` - for Markdown and docs.

In all modes except reply mode, also read these files in the same step:

- `git-modes.md` in the skill folder - the scope, the judgment call, the comment pass, the loops,
  and the summary.
- `~/.config/agents/instructions-agents.md` - the `### Comments (inline and doc)` section of
  `## Code`. The comment pass applies these rules.
- The repo's own style docs, if they exist (`CONTRIBUTING*`, `docs/style*`). For files in that repo,
  they take priority over the personal rules.

This skill does not define any writing rules itself. Do not work from memory, because that is how
the bad wording got there in the first place. The files may already be in your context, but in a
long session they are too far back. Read them again. If `~/.config/agents/instructions-agents.md` is
missing, tell the user and stop.

## Modes

Pick the mode based on what the user says. They do not need to use a keyword. If more than one mode
fits, ask before you edit.

| Mode               | The user says                               | Base       | Output       |
| ------------------ | ------------------------------------------- | ---------- | ------------ |
| reply              | "reply", "your reply", or pasted text       | -          | Reply        |
| branch             | nothing, or only `parent <ref>`             | `<parent>` | Fixups       |
| path               | only paths                                  | `<parent>` | Fixups       |
| uncommitted        | "uncommitted", "working tree", "my changes" | `HEAD`     | Working tree |
| staged             | "staged", "index"                           | `HEAD`     | Working tree |
| branch-uncommitted | uncommitted, plus "with the branch"         | `<parent>` | Working tree |
| branch-staged      | staged, plus "with the branch"              | `<parent>` | Working tree |
| target             | other words that refer to text in the repo  | `<parent>` | Working tree |
| file               | paths or words, with no git (see below)     | -          | Files        |

Use file mode instead of path or target mode in these cases:

- Path args: a path is outside a git work tree, is untracked, or has uncommitted changes, or
  `git status --porcelain` in that repo prints anything.
- Target words: the text is outside a git work tree.

Check this with `git -C <dir> rev-parse --is-inside-work-tree` and
`git -C <dir> status --porcelain`, not with `git-diff-context.sh`. Git is optional, so do not stop
and do not mention it to the user.

Targets:

- reply: the last assistant message, or the pasted text.
- branch: the branch diff `<parent>...HEAD` and its commit messages.
- path: the full files at those paths. There is no commit-message pass.
- uncommitted: the working tree and the untracked files vs `HEAD`. The branch commits are not in
  scope.
- staged: the index vs `HEAD`. The branch commits are not in scope.
- branch-uncommitted and branch-staged: the branch commits plus the uncommitted or staged changes.
- target: the text that the words refer to, for example a doc section, the comments in a file, or
  the docstrings of a class.
- file: the full files at those paths, or the text in files that the words refer to. There is no
  commit-message pass.

If there are no args and the directory is not a git repo, use reply mode. If the words refer to text
in the conversation, not in a file, use reply mode.

## Reply mode

1. Read the rule files for all modes (see "Rules source"). Do not skip this step just because the
   target is only a reply.
2. Print only the new text, without a diff, a list of changes, or an introduction.
3. Apply every fix without asking, including fixes that remove information. If you removed any, say
   what in one line below the new text, so that the user can restore it.
4. Change `[text](url)` to `text (url)`.

Skip all the git steps. There is no working tree, no `<parent>`, and no absorb.

## Mistakes - stop

- You work from memory instead of reading the rule files.
- You use git in reply mode. There is nothing to commit.
- You stop or tell the user because a path is not in a git repo. Use file mode instead.
