#!/usr/bin/env bash
# Usage: git-stack-sync.sh restack|submit
# Works on the full git-spice stack of the current branch: the lowest branch above the trunk and all
# branches above it, also the other branches of a fork.
#   restack: `git-spice repo sync`, then a restack of the stack. A failed sync is a warning.
#     Needs no uncommitted changes in tracked files.
#   submit: push the branches of the stack that have an open PR. Opens no PR.
# On the trunk or a detached HEAD, the stack is the only stack of the repo. With several, the script
# lists them and stops: check out a branch of the correct stack, and run it again.
# At the end, the first branch is checked out again, else the lowest branch of the stack.
# Exit codes:
#   0 ok
#   1 other error
#   2 a branch of the stack is checked out in another worktree: no restack and no push. Prints
#     `<branch> <path>` for each one.
#   3 restack conflict. The rebase stays open for `git-spice rebase continue|abort`.
set -euo pipefail

# shellcheck source=git-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/git-lib.sh"

die() { printf 'git-stack-sync: %s\n' "$1" >&2; exit 1; }

command="${1:-}"
case "$command" in
  restack | submit) ;;
  *) die "Usage: git-stack-sync.sh restack|submit" ;;
esac

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git work tree."
# A checkout can delete the current folder.
cd "$(git rev-parse --show-toplevel)"
# git-spice commands initialize git-spice in a repo that has none.
git rev-parse --verify --quiet refs/spice/data >/dev/null \
  || die "git-spice does not track this repo."

is_rebasing() {
  [ -d "$(git rev-parse --git-path rebase-merge)" ] || [ -d "$(git rev-parse --git-path rebase-apply)" ]
}
! is_rebasing || die "A rebase is in progress."
# git-spice stashes the changes. If they then conflict, it stops on a branch that is not the first.
if [ "$command" = restack ]; then
  changes="$(git status --porcelain --untracked-files=no)"
  [ -z "$changes" ] || die "Uncommitted changes. Commit or stash them first:
$changes"
fi

read_branches() { branches="$(git-spice log short --all --json --no-cr-status --no-prompt)"; }
field() { jq -r --arg b "$1" "select(.name == \$b) | $2" <<< "$branches"; }
parent_of() { field "$1" '.down.name // empty'; }

# Prints nothing for the trunk and for an untracked branch.
lowest_of() {
  local branch="$1" lowest="" parent
  while parent="$(parent_of "$branch")" && [ -n "$parent" ]; do
    lowest="$branch"
    branch="$parent"
  done
  printf '%s' "$lowest"
}

# Prints the branch and all branches above it.
tree_of() {
  jq -rs --arg lowest "$1" '. as $all
    | def tree: ., (. as $name | $all[] | select(.down.name == $name) | .name | tree);
    $lowest | tree' <<< "$branches"
}

first="$(git branch --show-current)"
read_branches
names="$(jq -r 'select(.down) | .name' <<< "$branches")"
if [ -n "$first" ]; then
  [ -n "$(field "$first" .name)" ] || die "git-spice does not track $first."
  lowest="$(lowest_of "$first")"
  [ -z "$lowest" ] || names="$(tree_of "$lowest")"
fi

if [ "$command" = restack ]; then
  git-spice repo sync --no-prompt \
    || printf 'git-stack-sync: warning: repo sync failed. The restack uses the local trunk.\n' >&2
  read_branches
fi

# The sync can delete the first branch, but not all other branches of its stack.
if [ -n "$first" ] && [ -n "$(parent_of "$first")" ]; then names="$first"; fi
stacks="$(while IFS= read -r name; do lowest_of "$name"; echo; done <<< "$names" | sed '/^$/d' | sort -u)"
[ -n "$stacks" ] || die "No open branch is left in the stack."
if [ "$(wc -l <<< "$stacks")" -gt 1 ]; then
  die "Several stacks. Check out a branch of the correct stack, and run the script again.
$(while IFS= read -r lowest; do tree_of "$lowest" | paste -sd ' ' -; done <<< "$stacks")"
fi
lowest="$stacks"

current="$(git branch --show-current)"
elsewhere="$(tree_of "$lowest" | while IFS= read -r branch; do
  [ "$branch" != "$current" ] || continue
  path="$(worktree_of "$branch")"
  [ -z "$path" ] || printf '%s %s\n' "$branch" "$path"
done)"
if [ -n "$elsewhere" ]; then
  printf 'git-stack-sync: these branches are checked out in another worktree:\n' >&2
  printf '%s\n' "$elsewhere"
  exit 2
fi

end_branch="$lowest"
if [ -n "$first" ] && git show-ref --verify --quiet "refs/heads/$first"; then end_branch="$first"; fi

code=0
case "$command" in
  restack) git-spice stack restack --branch "$lowest" --no-prompt || code=1 ;;
  submit)
    # `stack submit` has no `--branch`. From a higher branch, it skips the other side of a fork.
    git-spice branch checkout "$lowest" --no-prompt
    git-spice stack submit --update-only --no-prompt || code=1
    ;;
esac
if is_rebasing; then
  printf 'git-stack-sync: restack conflict. After the rebase, check out %s.\n' "$end_branch" >&2
  exit 3
fi
git-spice branch checkout "$end_branch" --no-prompt
exit "$code"
