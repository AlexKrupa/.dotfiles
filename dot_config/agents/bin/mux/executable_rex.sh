#!/usr/bin/env bash
# Usage: rex.sh <operation> [arguments]
# The Rex backend of bin/mux.sh, with the same operations, output and exit codes. A workspace is a
# Rex session. A pane is a Rex block.
set -uo pipefail

die() { echo "mux/rex: $1" >&2; exit 1; }

# With REX_SESSION, the rex CLI finds only the blocks of that session, and a worktree has its own.
unset REX_SESSION

rex_cli=${REX_BIN_DIR:+$REX_BIN_DIR/}rex

query() {
  local filter=$1 json
  shift
  json=$("$rex_cli" "$@") || exit 1
  jq -r "$filter" <<<"$json" || exit 1
}

call() { "$rex_cli" "$@" >/dev/null || exit 1; }

# The reported directory is a file:// URL with a host and percent-encoded bytes, or a plain path.
pane_cwd() {
  local cwd
  cwd=$(query '.foreground.cwd // empty' block call -b "$1" process) || exit 1
  if [[ -z $cwd ]]; then
    cwd=$(query '.pwd // empty' block call -b "$1" pwd) || exit 1
    if [[ $cwd == file://* ]]; then
      cwd=${cwd#file://}
      cwd=/${cwd#*/}
      cwd=$(printf '%b' "${cwd//%/\\x}")
    fi
  fi
  printf '%s\n' "$cwd"
}

field() { printf '%s' "${1//[$'\t\r\n']/ }"; }

type_line() {
  call send -b "$1" "$2"
  call send-key -b "$1" enter
}

# A new shell drops the text typed before its first prompt.
wait_shell() {
  local deadline=$((SECONDS + ${MUX_PANE_READY_SECONDS:-10}))
  while [[ -z $(query '.pwd // empty' block call -b "$1" pwd) ]] && ((SECONDS < deadline)); do
    sleep 0.2
  done
}

operation=${1:-}
shift
case $operation in
  pane-current)
    [[ -n ${REX_BLOCK:-} ]] || die "REX_BLOCK is not set"
    printf '%s\n' "$REX_BLOCK"
    ;;
  pane-cwd) pane_cwd "$1" ;;
  tab-split)
    focus=false command=
    for ((i = 3; i <= $#; i++)); do
      case ${!i} in
        --focus) focus=true ;;
        --run) i=$((i + 1)) && command=${!i} ;;
        *) die "tab-split: unknown argument '${!i}'" ;;
      esac
    done
    block=$(query '.block_ids[0]' split -b "$1" --split right --cwd "$2" "--focus=$focus" --json) \
      || exit 1
    if [[ -n $command ]]; then
      wait_shell "$block"
      type_line "$block" "$command"
    fi
    printf '%s\n' "$block"
    ;;
  pane-send) type_line "$1" "$2" ;;
  pane-zoom)
    case $2 in
      on | off) call zoom -b "$1" "--$2" ;;
      *) die "pane-zoom needs on or off, not '$2'" ;;
    esac
    ;;
  workspace-label) query '.label' session inspect "$1" --json ;;
  workspace-rename) call session rename "$1" "$2" ;;
  agent-prompt)
    # As in herdr. With no agent, the shell runs the text. In a dialog, Enter selects an answer.
    # The first record is the root program. Claude Code reports its state with OSC 7501.
    state=$(query '.records[0].state // empty' block call -b "$1" program_status) || exit 1
    case $state in
      "") die "no agent in $1" ;;
      blocked) die "the agent in $1 waits for an answer" ;;
    esac
    # A bracketed paste: a newline in the text does not submit the prompt early. With no ESC,
    # the text cannot end the paste.
    type_line "$1" $'\e[200~'"${2//$'\e'/}"$'\e[201~'
    ;;
  worktree-list)
    # TSV path, branch: the branch is last, because a detached worktree has none.
    worktrees=$(git -C "$1" worktree list --porcelain | awk '
      function flush() { if (path != "" && !prunable) print path "\t" branch; path = "" }
      /^worktree / { flush(); path = substr($0, 10); branch = ""; prunable = 0 }
      /^branch / { branch = substr($0, 8); sub(/^refs\/heads\//, "", branch) }
      /^prunable/ { prunable = 1 }
      END { flush() }') || exit 1
    sessions=$("$rex_cli" ls --json) || exit 1
    # The first worktree is the main worktree. Its session has the name of its folder as the label,
    # and the session of a linked worktree has the label <name>/<branch>.
    name=
    while IFS=$'\t' read -r path branch; do
      if [[ -z $name ]]; then name=${path##*/} label=$name; else label=$name/$branch; fi
      session=$(jq -r --arg label "$label" \
        'first(.sessions[] | select(.label == $label) | .session_id) // empty' <<<"$sessions")
      printf '%s\t%s\t%s\n' "$(field "$branch")" "$(field "$path")" "$session"
    done <<<"$worktrees"
    ;;
  notify)
    # OSC 9 has one text: "<title>: <body>". Control characters would end the sequence.
    text="$1: $2"
    printf '\033]9;%s\a' "${text//[[:cntrl:]]/ }" >/dev/tty || exit 1
    ;;
  *) die "unknown operation: $operation" ;;
esac
