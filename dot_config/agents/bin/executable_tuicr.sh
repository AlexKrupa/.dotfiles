#!/bin/sh
# tuicr in a full-height pane on the right edge of the tab of an agent pane, and
# its comments sent back to that agent.
#
#   tuicr.sh branch <pane>   review the branch against its stack parent in a
#                            zoomed pane, or refresh the open `branch` pane
#   tuicr.sh stack <pane>    the same as `branch`, but against the trunk: the
#                            whole stack below the branch
#   tuicr.sh mr <pane>       review the MR of the current branch, for
#                            `:submit`
#   tuicr.sh file <pane> <path> [<line>]
#                            review one file in a zoomed pane, for questions
#                            about the code
#   tuicr.sh send <pane>     from a `branch` or `file` pane: send its comments
#                            to the agent, clear them, and unzoom the pane
#
# <pane> is the active pane of the multiplexer key binding. `branch` and `mr`
# open a full-height pane on the right edge of its tab. An `mr` pane runs
# `tuicr.sh mr-pane`, which keeps the error of `tuicr mr` on screen, for example
# when the branch has no MR. A `branch` pane runs
# `tuicr.sh pane`, which keeps the agent pane ID, the repo and its own PID in a
# state dir named by its own pane ID. `send` finds that dir from <pane>. It
# ignores `mr` panes and each tuicr that this script did not open. A `file`
# pane runs `tuicr.sh file-pane`, which keeps the same state and a `file` marker.
# `branch` does not restart a `file` pane. From a `file` pane, it opens a
# `branch` pane for the agent of that pane. A `stack` pane is a `branch` pane
# with a `stack` marker. `branch` and `stack` set or remove the marker, so the
# refresh of an open pane switches it to the mode of the key.
#
# tuicr resolves `-r` to commit IDs at startup. `diff_watch_interval_ms` does
# not resolve it again, but `:e` does, and keeps the file and the cursor. So
# `branch` from a `branch` pane, or from its agent pane, types `:e` in that pane
# to show new commits. A new stack parent or a new mode needs a new range, so
# then `branch` restarts tuicr in that pane. The new range does not show the
# comments of the old session, so the restart copies the unsent comments to the
# clipboard. `branch` does not send comments: `send` does.
#
# After a send, `send` types `:clearc` and `:w` in the pane. `:clearc` clears
# the comments in the TUI but does not save, and `:e` loads the saved session.
#
# tuicr 0.27.0 has no hooks and no custom keys, and `--stdout` exports only on
# quit. So `send` reads the saved session with `tuicr review comments`. tuicr
# saves the session on each comment change. tuicr prints the session slug to
# stderr only at startup, and `:commits` and `:e` can switch to a new session.
# $active_sessions holds the open session of each tuicr process, so `send`
# looks it up by the PID of the tuicr child.
#
# `send` sends only comments that are new or changed since the last send. It
# records them per repo in $sent_root, so the record outlives the pane and the
# session: `:e` moves the comments to a session with a new slug.
# `tuicr review clearc` cannot clear the session: it deletes the empty session
# file, the open TUI keeps its copy, and its next save writes the old comments
# back.
#
# POSIX sh, not fish: this is key-bound.

watchd_bin=$(dirname "$0")/../watchd/bin
mux=$watchd_bin/mux.sh
state_root=${TMPDIR:-/tmp}/tuicr-panes
sent_root=${XDG_STATE_HOME:-$HOME/.local/state}/tuicr-panes/sent
active_sessions="$HOME/Library/Application Support/tuicr/reviews/active_sessions.json"

state_dir() { printf '%s/%s' "$state_root" "$(printf '%s' "$1" | tr : _)"; }

# The state dir of the `branch` pane $1, or of a live `branch` pane opened next
# to agent pane $1. Empty if there is none.
branch_pane_dir() {
  # A killed pane skips its EXIT trap and leaves its dir behind.
  dir=$(state_dir "$1")
  if [ -f "$dir/agent" ] && [ ! -f "$dir/file" ] && kill -0 "$(cat "$dir/pid")" 2>/dev/null; then
    printf '%s' "$dir"
    return
  fi
  for agent_file in "$state_root"/*/agent; do
    [ "$(cat "$agent_file" 2>/dev/null)" = "$1" ] || continue
    dir=${agent_file%/agent}
    [ ! -f "$dir/file" ] || continue
    if kill -0 "$(cat "$dir/pid")" 2>/dev/null; then
      printf '%s' "$dir"
      return
    fi
  done
}

# The record of sent comments for the repo of the pane with state dir $1:
# {id: content}. Creates it.
sent_file() {
  mkdir -p "$sent_root" || return 1
  sent=$sent_root/$(printf '%s' "$(cat "$1/repo")" | shasum | cut -c1-16).json
  [ -f "$sent" ] || echo '{}' >"$sent" || return 1
  printf '%s' "$sent"
}

# The comments of the pane with state dir $1 that are new or changed since the
# last send, as a JSON array. Empty if the pane has no tuicr or no session. It
# runs in a subshell. `exit` and `cd` do not change the caller.
unsent_comments() (
  [ -f "$1/agent" ] || exit 0
  tuicr_pid=$(pgrep -P "$(cat "$1/pid")" -x tuicr) || exit 0
  slug=$(jq -r --argjson pid "$tuicr_pid" \
    '.sessions[] | select(.pid == $pid) | .slug' "$active_sessions") || exit 1
  [ -n "$slug" ] || exit 0
  sent=$(sent_file "$1") || exit 1
  # A local slug resolves only inside its repo.
  cd "$(cat "$1/repo")" || exit 1
  tuicr review comments --session "$slug" |
    jq -c --slurpfile sent "$sent" '[.[] | select($sent[0][.id] != .content)]'
)

# The comments $2, a JSON array, of the pane with state dir $1 as a prompt.
comments_text() {
  if [ -f "$1/file" ]; then
    intro="I have the following comments and questions about the code."
  else
    intro="I reviewed your code and have the following comments. Please address them."
  fi
  # Same layout as the tuicr export. A review comment has location "review"
  # and no anchor.
  printf '%s' "$2" | jq -r --arg intro "$intro" '
    $intro + "\n\n"
    + (to_entries | map("\(.key + 1). "
        + (if .value.location == "review" then "" else "`\(.value.location)` - " end)
        + .value.content) | join("\n"))'
}

# Sends the unsent comments of the pane with state dir $1 to its agent.
send_comments() {
  new=$(unsent_comments "$1") || return 1
  [ -n "$new" ] && [ "$new" != "[]" ] || return 0
  text=$(comments_text "$1" "$new")
  if ! err=$("$mux" agent-prompt "$(cat "$1/agent")" "$text" 2>&1 >/dev/null); then
    # Also stderr: a Rex action has no terminal for the notification, and shows stderr.
    printf 'tuicr comments not sent: %s\n' "$err" >&2
    "$mux" notify "tuicr comments not sent" "$err" 2>/dev/null
    return 1
  fi
  sent=$(sent_file "$1") || return 1
  jq --argjson new "$new" '. + ($new | map({(.id): .content}) | add)' "$sent" \
    >"$sent.tmp" && mv "$sent.tmp" "$sent"
}

# The stack parent of the branch in the current folder, in the mode of the pane
# with state dir $1. On failure: the error, and exit 1.
resolve_parent() {
  trunk=
  [ ! -f "$1/stack" ] || trunk=--trunk
  # $trunk is unquoted: an empty value is no argument.
  ctx=$("$watchd_bin/git-diff-context.sh" --parent-only $trunk 2>&1) || {
    printf '%s' "$ctx"
    return 1
  }
  parent=$(printf '%s\n' "$ctx" | sed -n 's/^parent: //p')
  [ -n "$parent" ] || {
    printf '%s' "$ctx"
    return 1
  }
  printf '%s' "$parent"
}

# Writes the state dir of this pane for agent pane $1 and removes it on exit.
# Sets $dir.
register_pane() {
  # With no pane ID, the state dir is the root, and the EXIT trap removes it.
  pane=$("$mux" pane-current) || fail "Cannot find the pane of this tuicr"
  dir=$(state_dir "$pane")
  mkdir -p "$dir" || fail "Cannot create $dir"
  trap 'rm -rf "$dir"' EXIT
  printf '%s\n' "$1" >"$dir/agent"
  printf '%s\n' "$pane" >"$dir/pane"
  printf '%s\n' "$PWD" >"$dir/repo"
  printf '%s\n' "$$" >"$dir/pid"
}

# The pane closes when this script exits. Wait, so the error stays readable.
fail() {
  printf '%s\n\nPress Enter to close.' "$1" >&2
  read -r _
  exit 1
}

case $1 in
  branch | stack | mr)
    active=${2:-}
    [ -n "$active" ] || exit 0
    if [ "$1" != mr ]; then
      active_dir=$(state_dir "$active")
      [ ! -f "$active_dir/file" ] || active=$(cat "$active_dir/agent")
      dir=$(branch_pane_dir "$active")
      if [ -n "$dir" ]; then
        if [ "$1" = stack ]; then touch "$dir/stack"; else rm -f "$dir/stack"; fi
        tuicr_pid=$(pgrep -P "$(cat "$dir/pid")" -x tuicr) || exit 0
        parent=$(cd "$(cat "$dir/repo")" && resolve_parent "$dir") || parent=
        if [ -n "$parent" ] && [ "$parent" = "$(cat "$dir/parent" 2>/dev/null)" ]; then
          exec "$mux" pane-send "$(cat "$dir/pane")" :e
        fi
        new=$(unsent_comments "$dir") || new=
        if [ -n "$new" ] && [ "$new" != "[]" ]; then
          comments_text "$dir" "$new" | pbcopy
          "$mux" notify "tuicr comments copied" \
            "The new range hides the unsent comments. Paste them in the agent." 2>/dev/null
        fi
        touch "$dir/refresh"
        exec kill "$tuicr_pid"
      fi
      cmd="exec '$0' pane '$active' '$1'"
    else
      cmd="exec '$0' mr-pane"
    fi
    cwd=$("$mux" pane-cwd "$active")
    split=$("$mux" tab-split "$active" "${cwd:-$PWD}" --focus --run "$cmd") || exit 1
    [ "$1" != mr ] || exit 0
    exec "$mux" pane-zoom "$split" on
    ;;

  file)
    active=${2:-}
    [ -n "$active" ] && [ -n "${3:-}" ] || exit 0
    cwd=$("$mux" pane-cwd "$active")
    cmd="exec '$0' file-pane '$active' '$3' '${4:-}'"
    split=$("$mux" tab-split "$active" "${cwd:-$PWD}" --focus --run "$cmd") || exit 1
    exec "$mux" pane-zoom "$split" on
    ;;

  file-pane)
    register_pane "$2"
    printf '%s\n' "$3" >"$dir/file"
    if [ -n "${4:-}" ]; then
      tuicr --file "$3" --line "$4" 2>"$dir/stderr" || fail "$(cat "$dir/stderr")"
    else
      tuicr --file "$3" 2>"$dir/stderr" || fail "$(cat "$dir/stderr")"
    fi
    ;;

  pane)
    register_pane "$2"
    [ "${3:-}" != stack ] || touch "$dir/stack"

    while :; do
      rm -f "$dir/refresh"
      # Resolved again on each restart: a rebase can change the parent.
      parent=$(resolve_parent "$dir") || fail "$parent"
      printf '%s\n' "$parent" >"$dir/parent"

      # Three dots: tuicr diffs from the merge base. With two dots it diffs from
      # the parent tip, so new parent commits show up as reverted.
      tuicr -r "$parent...HEAD" 2>"$dir/stderr" && break
      [ -f "$dir/refresh" ] || fail "$(cat "$dir/stderr")"
    done
    ;;

  mr-pane)
    err=$(mktemp) || fail "Cannot create a temp file"
    trap 'rm -f "$err"' EXIT
    tuicr mr 2>"$err" || fail "$(cat "$err")"
    ;;

  send)
    [ -n "${2:-}" ] || exit 0
    dir=$(state_dir "$2")
    [ -f "$dir/agent" ] || exit 0
    send_comments "$dir" || exit 1
    if pgrep -P "$(cat "$dir/pid")" -x tuicr >/dev/null; then
      "$mux" pane-send "$2" :clearc
      "$mux" pane-send "$2" :w
    fi
    exec "$mux" pane-zoom "$2" off
    ;;

  *)
    echo "usage: tuicr.sh branch | stack | mr | send <pane> | file <pane> <path> [<line>]" >&2
    exit 2
    ;;
esac
