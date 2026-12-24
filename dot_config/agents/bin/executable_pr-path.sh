#!/usr/bin/env bash
# Usage: pr-path.sh
# Prints the paths of the PR draft for the current branch, one `key: value` per line:
#   file: <artifacts>/prs/<branch-slug>.md
#   media: <artifacts>/prs/<branch-slug>
# <artifacts> is the output of watchd/bin/artifacts-root.sh, ~/.ai/<repo> by default.
# Creates <artifacts>/prs/. Does not create the media dir, because most drafts have no media.
# Exit codes: 0 ok, 1 no current branch (detached HEAD).
set -euo pipefail

branch="$(git branch --show-current)"
[ -n "$branch" ] || { echo "pr-path.sh: no current branch (detached HEAD)" >&2; exit 1; }

watchd_bin=$(dirname "$0")/../watchd/bin
# shellcheck source=../watchd/bin/git-lib.sh
source "$watchd_bin/git-lib.sh"
slug="$(slugify "$branch")"

dir="$("$watchd_bin/artifacts-root.sh")/prs"
mkdir -p "$dir"
printf 'file: %s/%s.md\nmedia: %s/%s\n' "$dir" "$slug" "$dir" "$slug"
