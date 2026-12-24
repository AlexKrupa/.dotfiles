#!/usr/bin/env bash
# Usage: ticket-path.sh <title>
# Prints the absolute path of the ticket file, <artifacts>/tickets/<date>-<title-slug>.md, and
# creates its parent dir. <artifacts> is the output of watchd/bin/artifacts-root.sh, ~/.ai/<repo> by
# default.
# Exit codes: 0 ok, 1 no title.
set -euo pipefail

# pwd -P: the skill folder of an agent can be a link to this folder.
here=$(cd "$(dirname "$0")" && pwd -P)
# shellcheck source=../../watchd/bin/git-lib.sh
source "$here/../../watchd/bin/git-lib.sh"

title="${1:?ticket title required}"

slug="$(slugify "$title")"

workspace="$("$here/../../bin/ai-workspace.sh")"
dir="$("$here/../../watchd/bin/artifacts-root.sh" "$workspace")/tickets"
mkdir -p "$dir"
printf '%s/%s-%s.md\n' "$dir" "$(date +%F)" "$slug"
