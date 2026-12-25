#!/usr/bin/env bash
# Usage: review-report-path.sh <parent-ref | log-range> [prefix]
# Prints the absolute path of the review report file,
# <artifacts>/reviews/<date>-[<prefix>-]<branch>-<author>.md, and creates its parent dir.
# <artifacts> is the output of `watchd artifacts-root`, ~/.ai/<repo> by default.
# The author is the majority author of the range (<parent-ref>..HEAD), or the current user when
# the range has no commits.
# Records the path as a file of the work with `watchd artifact`. The record is optional: a failure
# or no answer in 2 seconds gives no output and does not change the exit code.
# Exit codes: 0 ok, 1 no range argument, or an error of `watchd`.
set -euo pipefail

range="${1:?parent ref or log range required}"
[[ "$range" == *..* ]] || range="$range..HEAD"
prefix="${2:-}"

# shellcheck source=git-lib.sh
source "$(dirname "$0")/git-lib.sh"

branch="$(git rev-parse --abbrev-ref HEAD)"
branch_slug="$(slugify "${branch//\//-}")"

author="$(git shortlog -sn "$range" | head -1 | sed -E 's/^ *[0-9]+\t//')"
[ -n "$author" ] || author="$(git var GIT_AUTHOR_IDENT | sed 's/ <.*//')"
author_slug="$(slugify "$author")"

date_prefix="$(date +%F)"

dir="$(watchd artifacts-root)/reviews"
mkdir -p "$dir"
[ -z "$prefix" ] || prefix="$(slugify "$prefix")-"
path="$dir/$date_prefix-$prefix$branch_slug-$author_slug.md"

# macOS has no `timeout`. The braces also hide the message of bash about the signal.
{ perl -e 'alarm 2; exec @ARGV' watchd artifact "$path" || true; } >/dev/null 2>&1
printf '%s\n' "$path"
