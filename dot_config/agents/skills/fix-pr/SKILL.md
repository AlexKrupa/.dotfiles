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

Changes the branches of open PRs and pushes them. A fix goes into the commits that it repairs, and
each push syncs, restacks, and pushes the full stack. Run each script by its absolute path. The
header of a script has its usage.

The caller decides if a change is allowed. For a watch, the role file has the checks: the session is
idle, and the user is the author or an assignee of each PR of the stack. If the caller has no such
checks, do them first.

"Needs you" is that section of the watch report. With a different caller, tell it to the user in the
reply.

| Task of the caller                                                  | Do     |
| ------------------------------------------------------------------- | ------ |
| A fix on the branch of a PR                                         | "Fix"  |
| A merge conflict, a restack after a merge, or a PR with no pipeline | "Push" |

## Fix

1. Switch to the branch of the PR. Remember the branch that was current.
2. Make the fix.
3. Run `~/.config/agents/bin/git-diff-context.sh --parent-only` and get `parent`.
4. Run `~/.config/agents/bin/git-absorb-fixes.sh <parent> <file>...` with the changed files. It
   makes no commit for the files in `needs-message` of its output. For each of them, write a
   one-line commit message in the convention of the repo and run `git commit -m "<msg>" -- <file>`.
5. Run `~/.config/agents/bin/git-squash-fixups.sh "$(git merge-base <parent> HEAD)"`. If it fails,
   follow "Conflicts" in `~/.config/agents/skills/git-fixup/SKILL.md`.
6. Do "Push".
7. Switch back to the branch that was current.

## Push

Each push also syncs and restacks the stack. The push starts a new pipeline in any case, and that
pipeline tests the newest base.

A tree is the lowest branch above trunk and all branches above it. After the merge of its lower
branches, a fork is two trees. The script works on the tree of the checked-out branch. If the caller
has open PRs in more than one tree, remember the branch that is checked out. For each tree, check
out one of its branches and do the steps below. Then check out the first branch again. If HEAD is
detached and the script exits `1` with a list of stacks, do the same for the trees of the caller.

1. Run `~/.config/agents/bin/git-stack-sync.sh restack`. It syncs the repo and restacks the full
   tree, also the other branches of a fork.
2. Handle its exit code:
   - `0`: continue.
   - `1`: with a list of stacks, see above. Else put the error under Needs you and stop.
   - `2`: do "Stack in several worktrees" and stop.
   - `3`: follow `~/.config/agents/references/restack-conflicts.md`. It resolves a trivial conflict.
     If it aborts the restack or the validation fails, put the conflict or the failure under Needs
     you, with the files.
3. Run `~/.config/agents/bin/git-stack-sync.sh submit`. After an aborted restack, this pushes the
   fix with no restack. The exit codes are the same.

## Stack in several worktrees

The script exits `2` if a branch of the stack is checked out in another worktree. It restacks and
pushes nothing, and prints `<branch> <path>` for each of these branches. Do not push in a different
way, and do not change the other worktree.

Put each branch and its path under Needs you, with this suggestion: finish the work there, detach
its HEAD or remove the worktree, then continue the branch in this worktree.
