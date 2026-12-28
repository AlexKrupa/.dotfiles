---
name: fix-pr
description:
  Puts a fix into the commits of an open PR, then syncs, restacks, and pushes its git-spice stack.
  Run it only when the instructions of a watch or of another skill tell you to run fix-pr. Do not run
  it for other requests about pull requests, fixes, conflicts, or pushes.
allowed-tools:
  - Bash(~/.config/agents/bin/git-diff-context.sh *)
  - Bash(~/.config/agents/bin/git-absorb-fixes.sh *)
  - Bash(~/.config/agents/bin/git-squash-fixups.sh *)
---

# fix-pr

Changes the branches of open PRs and pushes them. Fixes are folded into the commits they repair, and
each push syncs, restacks, and pushes the whole stack. Run each script by its absolute path. Usage
is described in the script headers.

The caller decides whether a change is allowed. For a watch, the checks are in the role file: the
session is idle, and the user is the author or an assignee of every PR in the stack. If the caller
does not do these checks, do them first.

"Needs you" is a section of the watch report. If the caller is not a watch, tell the user in the
reply instead.

| Task of the caller                                                  | Do     |
| ------------------------------------------------------------------- | ------ |
| A fix on the branch of a PR                                         | "Fix"  |
| A merge conflict, a restack after a merge, or a PR with no pipeline | "Push" |

## Fix

1. Switch to the branch of the PR. Remember the branch that was current.
2. Make the fix.
3. Run `~/.config/agents/bin/git-diff-context.sh --parent-only` and get `parent`.
4. Run `~/.config/agents/bin/git-absorb-fixes.sh <parent> <file>...` with the changed files. It does
   not commit the files listed under `needs-message` in its output. For each of them, write a
   one-line commit message that follows the repo's convention and run
   `git commit -m "<msg>" -- <file>`.
5. Run `~/.config/agents/bin/git-squash-fixups.sh "$(git merge-base <parent> HEAD)"`. If it fails,
   follow "Conflicts" in `~/.config/agents/skills/git-fixup/SKILL.md`.
6. Do "Push".
7. Switch back to the branch that was current.

## Push

Each push also syncs and restacks the stack. A push starts a new pipeline anyway, and this way it
tests against the newest base.

A tree is the lowest branch above trunk and all branches above it. When the lower branches of a fork
are merged, the fork becomes two trees. The script works on the tree of the checked-out branch. If
the caller has open PRs in more than one tree, remember which branch is checked out, then check out
a branch in each tree and do the steps below. When you are done, return to the original branch. If
HEAD is detached and the script exits `1` with a list of stacks, do the same for the caller's trees.

1. Run `~/.config/agents/bin/git-stack-sync.sh restack`. It syncs the repo and restacks the whole
   tree, including the other branches of a fork.
2. Handle its exit code:
   - `0`: continue.
   - `1`: with a list of stacks, see above. Otherwise, put the error under Needs you and stop.
   - `2`: do "Stack in several worktrees" and stop.
   - `3`: follow `~/.config/agents/references/restack-conflicts.md`. It explains how to resolve a
     trivial conflict. If you have to abort the restack, or the validation fails, put the conflict
     or the failure under Needs you, with the files.
3. Run `~/.config/agents/bin/git-stack-sync.sh submit`. If the restack was aborted, this pushes the
   fix without it. The exit codes are the same.

## Stack in several worktrees

The script exits `2` if a branch of the stack is checked out in another worktree. It does not
restack or push anything, and prints `<branch> <path>` for each of these branches. Do not push some
other way, and do not touch the other worktree.

Put each branch and its path under Needs you, and suggest that the user finish the work there,
detach its HEAD or remove the worktree, then continue on the branch in this worktree.
