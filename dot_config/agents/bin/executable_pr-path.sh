#!/usr/bin/env bash
# Usage: pr-path.sh
# Prints the paths of the PR draft for the current branch, one `key: value` per line:
#   file: <artifacts>/prs/<branch-slug>.md
#   media: <artifacts>/prs/<branch-slug>
#   ticket: <id>
# The ticket line comes from `kamaji ticket`, only if the work of the branch has a ticket.
# <artifacts> is the output of `kamaji artifacts-root`, ~/.ai/<repo> by default.
# Creates <artifacts>/prs/. Does not create the media dir, because most drafts have no media.
# Exit codes: 0 ok, 1 no current branch (detached HEAD), or an error of `kamaji`.
set -euo pipefail

branch="$(git branch --show-current)"
[ -n "$branch" ] || { echo "pr-path.sh: no current branch (detached HEAD)" >&2; exit 1; }

# shellcheck source=git-lib.sh
source "$(dirname "$0")/git-lib.sh"
slug="$(slugify "$branch")"

dir="$(kamaji artifacts-root)/prs"
mkdir -p "$dir"
printf 'file: %s/%s.md\nmedia: %s/%s\n' "$dir" "$slug" "$dir" "$slug"

# A kamaji with no `ticket` command exits with an error.
ticket="$(kamaji ticket 2>/dev/null)" || ticket=""
[ -z "$ticket" ] || printf 'ticket: %s\n' "$ticket"
