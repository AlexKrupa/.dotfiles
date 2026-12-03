#!/usr/bin/env bash
# Usage: git-stack-ranges.sh
# Run on the top branch of a git-spice stack. Prints, bottom first:
#   parent: <base of the bottom branch>
#   <branch> <base-sha>..<tip-sha>
# If the base of the bottom branch is the trunk and origin/<trunk> exists, the parent is
# origin/<trunk>. Reads local refs only: no fetch. Writes nothing.
# Exit codes: 0 ok, 1 not a git repo, no git-spice data, untracked branch, not the top, or a fork.
set -euo pipefail

die() { printf 'git-stack-ranges: %s\n' "$1" >&2; exit 1; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git work tree."
# git-spice commands initialize git-spice in a repo that has none.
git rev-parse --verify --quiet refs/spice/data >/dev/null \
  || die "git-spice does not track this repo."

current="$(git branch --show-current)"
# Without --all, the output drops the branches that are not up or down from the current branch,
# which hides a fork below it.
branches="$(git-spice log short --all --json --no-prompt)"
field() { jq -r --arg b "$1" "select(.name == \$b) | $2" <<< "$branches"; }

[ -n "$(field "$current" .name)" ] || die "git-spice does not track $current."
[ "$(field "$current" '.down.name // empty')" != "" ] || die "$current is the trunk."

above="$(field "$current" '[.ups // [] | .[].name] | join(", ")')"
[ -z "$above" ] || die "$current is not the top of its stack (above: $above)."

stack=()
branch="$current"
base="$(field "$branch" '.down.name // empty')"
while [ -n "$base" ]; do
  stack=("$branch" "${stack[@]+"${stack[@]}"}")
  ups="$(field "$base" '.ups // [] | length')"
  [ "$ups" -le 1 ] || die "$base has $ups branches above it. Review each top branch on its own."
  branch="$base"
  base="$(field "$branch" '.down.name // empty')"
done

parent="$branch"
git rev-parse --verify --quiet "refs/remotes/origin/$parent" >/dev/null && parent="origin/$parent"

printf 'parent: %s\n' "$parent"
previous="$(git merge-base "$parent" "${stack[0]}")"
for branch in "${stack[@]}"; do
  tip="$(git rev-parse "$branch")"
  printf '%s %s..%s\n' "$branch" "$previous" "$tip"
  previous="$tip"
done
