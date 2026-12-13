#!/usr/bin/env bash
# Usage: progress.sh <plan-path>
# Prints "<done> <total>": the `**Status:** done` lines and the `### Task ` headings of the plan.
# Prints nothing if the plan has no task.
# Exit codes: 0 ok, 1 error
set -euo pipefail

[[ $# -eq 1 ]] || { echo "progress: usage: progress.sh <plan-path>" >&2; exit 1; }
plan=$1
[[ -f $plan ]] || { echo "progress: no plan file at $plan" >&2; exit 1; }

total_count=$(grep -c '^### Task ' "$plan" || true)
[[ $total_count -gt 0 ]] || exit 0
done_count=$(grep -c '^\*\*Status:\*\* done *$' "$plan" || true)
echo "$done_count $total_count"
