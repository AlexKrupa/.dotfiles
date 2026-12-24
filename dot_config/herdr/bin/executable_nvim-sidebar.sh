#!/bin/sh
# Usage: nvim-sidebar.sh toggle | open <file> | on-event | gc
# A full-height nvim on the right edge of the tab, one nvim for each tab. The plugin
# plugins/nvim-sidebar runs it: its toggle action runs `toggle`, a closed tab or workspace runs
# `on-event`, and the herdr start runs `gc`. bin/pluck-open runs `open`, which shows the sidebar if
# it is hidden and opens the file in it.
#
# Each tab has one headless nvim server, and the sidebar pane runs only a UI client of it. So the
# pane can close, and the nvim stays, with its buffers, undo history and language servers.
#
# POSIX sh, not fish: this is key-bound.

# A plugin command can have no agents/watchd/bin on its PATH. It goes last: a mux.sh earlier on the PATH,
# for example a test fake, runs first.
PATH=$PATH:$HOME/.config/agents/watchd/bin
state=${TMPDIR:-/tmp}/nvim-sidebar

key() { printf '%s' "$1" | tr : _; }

# macOS has no timeout command. Returns 124 if the command runs longer than $1 seconds. The kill is
# SIGKILL: a command can catch SIGTERM and exit with any status.
with_timeout() {
  seconds=$1
  shift
  "$@" &
  command_pid=$!
  (
    trap 'kill "$sleep_pid" 2>/dev/null; exit 0' TERM
    sleep "$seconds" &
    sleep_pid=$!
    wait "$sleep_pid" && kill -9 "$command_pid" 2>/dev/null
  ) >/dev/null 2>&1 &
  watcher_pid=$!
  wait "$command_pid"
  status=$?
  kill "$watcher_pid" 2>/dev/null
  if [ "$status" -eq 137 ]; then return 124; fi
  return "$status"
}

# A key input is a fast request: nvim answers it also at a "Press ENTER" prompt, unlike
# --remote-expr. A prompt stays after the pane closes, with no UI to dismiss it.
answers() { with_timeout 5 nvim --server "$1" --remote-send '<Ignore>' >/dev/null 2>&1; }

# Prints the pid of the nvim server of <key>, if it runs. The argument check skips a reused pid.
server_pid() { # server_pid <key>
  pid=$(cat "$state/$1.pid" 2>/dev/null) || return 1
  case $(ps -p "$pid" -o command= 2>/dev/null) in
    *"--listen $state/$1.sock") printf '%s\n' "$pid" ;;
    *) return 1 ;;
  esac
}

pane_in_tab() { # pane_in_tab <pane> <tab>
  herdr pane get "$1" 2>/dev/null | jq -e --arg tab "$2" '.result.pane.tab_id == $tab' >/dev/null
}

# The server does not close the connection after it replies. Without -w 3, nc waits forever.
focus() {
  printf '{"id":"rpc","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$1" |
    nc -U -w 3 "$HERDR_SOCKET_PATH" >/dev/null
}

# Sets the state of the tab of the action: tab, active, sock, pane_file, and pane if the sidebar
# is open.
context() {
  tab=${HERDR_TAB_ID:-} active=${HERDR_PANE_ID:-}
  [ -n "$tab" ] && [ -n "$active" ] || exit 0
  mkdir -p "$state" || exit 1
  sock=$state/$(key "$tab").sock
  pane_file=$state/$(key "$tab").pane
  pane=
  if [ -f "$pane_file" ] && pane_in_tab "$(cat "$pane_file")" "$tab"; then
    pane=$(cat "$pane_file")
  fi
}

show() {
  cwd=$(mux.sh pane-cwd "$active") || cwd=$HOME
  if [ -e "$sock" ]; then
    answers "$sock"
    case $? in
      0) ;;
      124)
        mux.sh notify "nvim sidebar" "nvim does not answer: a new nvim starts"
        if pid=$(server_pid "$(key "$tab")"); then kill -9 "$pid"; fi
        rm -f "$sock"
        ;;
      *) rm -f "$sock" ;;
    esac
  fi
  if [ ! -e "$sock" ]; then
    # A new session: a close of the tab of the caller, for example the pluck picker, stops its
    # process group. macOS has no setsid command.
    (cd "$cwd" && exec perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die' \
      nvim --headless --listen "$sock") </dev/null >/dev/null 2>&1 &
    # The subshell and perl exec, so this is the pid of nvim.
    printf '%s\n' "$!" >"$state/$(key "$tab").pid"
    # Waits for the end of the start, unlike answers: an nvim that stops at a prompt in its
    # start has only part of the configuration. A plugin install in the start can take seconds.
    tries=0
    while :; do
      entered=$(with_timeout 5 nvim --server "$sock" --remote-expr v:vim_did_enter 2>/dev/null)
      code=$?
      [ "$entered" = 1 ] && break
      tries=$((tries + 1))
      if [ "$code" -eq 124 ] || [ "$tries" -ge 300 ]; then
        mux.sh notify "nvim sidebar" "nvim does not finish its start"
        stop "$(key "$tab")"
        exit 1
      fi
      sleep 0.1
    done
  fi

  client="exec nvim --remote-ui --server '$sock'"
  pane=$(mux.sh tab-split "$active" "$cwd" --focus --run "$client") || exit 1
  printf '%s\n' "$pane" >"$pane_file"
}

toggle() {
  context
  if [ -n "$pane" ]; then
    herdr pane close "$pane" >/dev/null
    rm -f "$pane_file"
  else
    show
  fi
}

open_file() { # open_file <file>
  context
  if [ -n "$pane" ]; then focus "$pane"; else show; fi
  with_timeout 5 nvim --server "$sock" --remote "$1" >/dev/null 2>&1 ||
    mux.sh notify "nvim sidebar" "nvim does not open $1"
}

stop() { # stop <key>
  sock=$state/$1.sock
  if [ -e "$sock" ]; then
    with_timeout 5 nvim --server "$sock" --remote-send '<C-\><C-n>:qa!<CR>' >/dev/null 2>&1
  fi
  if pid=$(server_pid "$1"); then
    tries=0
    while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 100 ]; do
      tries=$((tries + 1))
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then kill -9 "$pid"; fi
  fi
  rm -f "$sock" "$state/$1.pane" "$state/$1.pid"
}

on_event() {
  case ${HERDR_PLUGIN_EVENT:-} in
    tab.closed) stop "$(key "$HERDR_TAB_ID")" ;;
    # HERDR_TAB_ID of this event is only the active tab of the workspace.
    workspace.closed)
      for sock in "$state/$(key "$HERDR_WORKSPACE_ID")"_*.sock; do
        [ -e "$sock" ] || continue
        name=${sock##*/}
        stop "${name%.sock}"
      done
      ;;
  esac
}

gc() {
  tabs=$(herdr tab list 2>/dev/null) || exit 0
  keys=$(printf '%s' "$tabs" | jq -r '.result.tabs[].tab_id' | tr : _) || exit 0
  for sock in "$state"/*.sock; do
    [ -e "$sock" ] || continue
    name=${sock##*/}
    printf '%s\n' "$keys" | grep -qxF "${name%.sock}" || stop "${name%.sock}"
  done
  for pane_file in "$state"/*.pane; do
    [ -e "$pane_file" ] || continue
    herdr pane get "$(cat "$pane_file")" >/dev/null 2>&1 || rm -f "$pane_file"
  done
}

case ${1:-} in
  toggle) toggle ;;
  open) open_file "$2" ;;
  on-event) on_event ;;
  gc) gc ;;
  *)
    echo "usage: nvim-sidebar.sh toggle | open <file> | on-event | gc" >&2
    exit 2
    ;;
esac
