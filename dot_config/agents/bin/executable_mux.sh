#!/usr/bin/env bash
# Usage: mux.sh <operation> [arguments]
# Runs the operation in the multiplexer of this pane: bin/mux/herdr.sh if HERDR_ENV is 1, else
# bin/mux/rex.sh if REX_SESSION is set. herdr comes first, because a herdr pane inside a Rex
# terminal belongs to herdr. A workspace is a herdr workspace or a Rex session.
# Writes nothing.
# Output: one value on each line, or TSV lines. Tab, CR and LF in a TSV field become a space.
# - pane-current: the pane id of this process
# - pane-cwd <pane>: the cwd of the foreground program, else of the pane
# - tab-split <pane> <cwd> [--focus] [--run <command>]: the id of a new full-height pane on the
#   right edge of the tab. herdr runs <command> with no interactive shell.
# - pane-send <pane> <text>: types <text> and Enter in the program of the pane, with no wait for a
#   shell
# - pane-zoom <pane> on|off
# - workspace-label <workspace>: the label
# - workspace-rename <workspace> <label>
# - worktree-list <repo>: TSV branch, path, workspace. The workspace is empty for a worktree that is
#   not open. No prunable worktrees.
# - agent-prompt <pane> <text>: submits <text>
# - notify <title> <body>
# Exit codes: 0 ok, 1 error (stderr has the backend error text), 4 not in a multiplexer
here=${BASH_SOURCE[0]%/*}
if [[ ${HERDR_ENV:-} == 1 ]]; then
  exec "$here/mux/herdr.sh" "$@"
elif [[ -n ${REX_SESSION:-} ]]; then
  exec "$here/mux/rex.sh" "$@"
fi
echo "mux: not in herdr or Rex" >&2
exit 4
