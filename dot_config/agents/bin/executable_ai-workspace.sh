#!/usr/bin/env bash
# Usage: ai-workspace.sh [dir]
# Prints the ~/.ai/ subdirectory name of a folder: the repo slug in a git repo, the slug of a
# workspace outside git, or `_no-repo`. dir defaults to the current folder.
# Writes nothing. Needs `kamaji` on PATH. Exit codes: 0 ok, else the exit code of `kamaji`.
set -euo pipefail

bin="$(cd "$(dirname "$0")" && pwd)"
dir="${1:-$PWD}"

[ -d "$dir" ] || { printf '%s\n' "_no-repo"; exit 0; }

slug="$(kamaji repo-name "$dir")"
if [ "$slug" = "_no-repo" ]; then
  slug="$("$bin/dotfiles.sh" slug "$dir")" || slug="_no-repo"
fi
printf '%s\n' "$slug"
