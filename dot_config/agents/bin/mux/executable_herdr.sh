#!/usr/bin/env bash
# Usage: herdr.sh <operation> [arguments]
# The herdr backend of bin/mux.sh, with the same operations and output.
# Exit codes: 0 ok, 1 error (stderr has the herdr error message)
set -uo pipefail

die() { echo "mux/herdr: $1" >&2; exit 1; }

# herdr prints an error as JSON on stderr: {"error": {"code", "message"}}. The callers get only the
# message.
run() {
  local errors message
  { errors=$(herdr "$@" 2>&1 >&3 3>&-); } 3>&1 && return 0
  message=$(jq -r '.error | .message? // .code? // empty' <<<"$errors" 2>/dev/null)
  echo "${message:-$errors}" >&2
  exit 1
}

query() {
  local filter=$1 json
  shift
  json=$(run "$@") || exit 1
  jq -r "$filter" <<<"$json" || exit 1
}

call() { run "$@" >/dev/null; }

tsv='map(. // "" | tostring | gsub("[\t\r\n]"; " ")) | join("\t")'

operation=${1:-}
shift
case $operation in
  pane-current) query '.result.pane.pane_id' pane current --current ;;
  pane-cwd) query '.result.pane | .foreground_cwd // .cwd' pane get "$1" ;;
  tab-split) exec "${BASH_SOURCE[0]%/*}/herdr-tab-split.sh" "$@" ;;
  pane-send)
    # Not `pane run`: it sends the text as a bracketed paste, and a TUI can treat a paste apart
    # from typed keys.
    call pane send-text "$1" "$2"
    call pane send-keys "$1" enter
    ;;
  pane-zoom)
    case $2 in
      on | off) call pane zoom "$1" "--$2" ;;
      *) die "pane-zoom needs on or off, not '$2'" ;;
    esac
    ;;
  workspace-label) query '.result.workspace.label' workspace get "$1" ;;
  workspace-rename) call workspace rename "$1" "$2" ;;
  worktree-list)
    query ".result.worktrees[] | select(.is_prunable | not)
      | [.branch, .path, .open_workspace_id] | $tsv" worktree list --cwd "$1"
    ;;
  # No --wait: a prompt that makes no working state gives agent_prompt_stalled.
  agent-prompt) call agent prompt "$1" "$2" ;;
  notify) call notification show "$1" --body "$2" --sound request ;;
  *) die "unknown operation: $operation" ;;
esac
