#!/usr/bin/env bash
# Usage: git-stack-ranges.sh [<bottom branch>]
# Run on the top branch of a git-spice stack. Prints, bottom first:
#   parent: <base of the bottom branch>
#   <branch> <base-sha>..<tip-sha>
# The stack goes down from the current branch to <bottom branch>, or else to the branch on the
# trunk. If the parent is the trunk and origin/<trunk> exists, the parent is origin/<trunk>.
# Reads local refs only: no fetch. Writes nothing.
# Exit codes: 0 ok, 1 not a git repo, no git-spice data, untracked branch, not the top, a fork,
# or a bottom branch that is not below the current branch.
set -euo pipefail

die() { printf 'git-stack-ranges: %s\n' "$1" >&2; exit 1; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git work tree."
# git-spice commands initialize git-spice in a repo that has none.
git rev-parse --verify --quiet refs/spice/data >/dev/null \
  || die "git-spice does not track this repo."

current="$(git branch --show-current)"
# Without --all, the output has no sibling branches, and the fork check misses them.
branches="$(git-spice log short --all --json --no-prompt)"
field() { jq -r --arg b "$1" "select(.name == \$b) | $2" <<< "$branches"; }

[ -n "$(field "$current" .name)" ] || die "git-spice does not track $current."
[ "$(field "$current" '.down.name // empty')" != "" ] || die "$current is the trunk."

above="$(field "$current" '[.ups // [] | .[].name] | join(", ")')"
[ -z "$above" ] || die "$current is not the top of its stack (above: $above)."

bottom="${1:-}"
is_trunk() { [ -z "$(field "$1" '.down.name // empty')" ]; }

stack=()
branch="$current"
while :; do
  stack=("$branch" "${stack[@]+"${stack[@]}"}")
  parent="$(field "$branch" '.down.name // empty')"
  if [ "$branch" = "$bottom" ] || is_trunk "$parent"; then break; fi
  ups="$(field "$parent" '.ups // [] | length')"
  [ "$ups" -le 1 ] || die "$parent has $ups branches above it. Review each top branch on its own."
  branch="$parent"
done
[ -z "$bottom" ] || [ "$bottom" = "${stack[0]}" ] || die "$bottom is not below $current."

if is_trunk "$parent" && git rev-parse --verify --quiet "refs/remotes/origin/$parent" >/dev/null
then
  parent="origin/$parent"
fi

printf 'parent: %s\n' "$parent"
previous="$(git merge-base "$parent" "${stack[0]}")"
for branch in "${stack[@]}"; do
  tip="$(git rev-parse "$branch")"
  printf '%s %s..%s\n' "$branch" "$previous" "$tip"
  previous="$tip"
done
