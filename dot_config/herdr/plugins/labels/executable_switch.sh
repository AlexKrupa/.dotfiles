#!/usr/bin/env bash
# Focuses the workspace in a slot of the spaces panel. The slots count only the top-level rows,
# see spaces.jq. A slot with no workspace does nothing.
#
# Usage: switch.sh <slot>

root=$(cd "$(dirname "$0")" && pwd)
herdr=${HERDR_BIN_PATH:-herdr}

id=$("$herdr" api snapshot | jq -r --argjson slot "$1" -L "$root" 'include "spaces";
  .result.snapshot.workspaces // [] | space_rows | map(select(.slot == $slot))[0].workspace.workspace_id // empty')
[ -n "$id" ] && "$herdr" workspace focus "$id" >/dev/null
