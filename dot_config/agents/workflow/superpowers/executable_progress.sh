#!/usr/bin/env bash
# Usage: progress.sh <plan-path>
# Run it in the repo or worktree of the plan. Prints "<done> <total>": the `Task <N>: complete`
# lines of the ledger of the Superpowers workspace of the plan, and the `### Task ` headings of
# the plan. Prints nothing if the plan has no workspace or the workspace has no ledger.
# Exit codes: 0 ok, 1 error
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=workspace.sh
source "$here/workspace.sh"

[[ $# -eq 1 ]] || { echo "progress: usage: progress.sh <plan-path>" >&2; exit 1; }
plan=$1
[[ -f $plan ]] || { echo "progress: no plan file at $plan" >&2; exit 1; }
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0

workspace=$(plan_workspace "$plan" "$root")
ledger=$workspace/progress.md
[[ -n $workspace && -f $ledger ]] || exit 0
done_count=$(grep -cE '^Task [0-9]+: complete' "$ledger" || true)
total_count=$(grep -c '^### Task ' "$plan" || true)
echo "$done_count $total_count"
