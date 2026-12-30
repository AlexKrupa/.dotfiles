#!/bin/sh
# Hunk in a full-height pane on the right edge of the tab of an agent pane, and
# its comments sent to that agent, which replies in the same thread.
#
#   hunk.sh branch <pane>   review the branch against its stack parent in a
#                           zoomed pane, or zoom the open pane
#   hunk.sh stack <pane>    the same, but against the trunk: the whole stack
#   hunk.sh send <pane>     from a Hunk pane or its agent pane: send the new
#                           comments to the agent, and unzoom the Hunk pane
#
# <pane> is the active pane of the multiplexer key binding. The pane runs
# `hunk.sh pane`, which keeps its state in a dir named by its own pane ID.
#
# The diff starts at the merge base with the parent and includes uncommitted
# changes. `hunk diff <base> --watch` shows new commits and edits by itself. It
# cannot follow a base that moves after a restack, so `follow_base` compares
# HEAD and gives the open session a new base. A session reload keeps the comments.
#
# Hunk drops its comments when it closes. The extension
# ~/.config/hunk/extensions/save-comments.ts writes them to a file.
#
# POSIX sh, not fish: this is key-bound.

bin=$(dirname "$0")
mux=$bin/mux.sh
state_root=${TMPDIR:-/tmp}/hunk-panes

state_dir() { printf '%s/%s' "$state_root" "$(printf '%s' "$1" | tr : _)"; }

# The state dir of the Hunk pane $1, or of the live Hunk pane of agent pane $1.
# Empty if there is none.
hunk_pane_dir() {
  # A killed pane skips its EXIT trap and leaves its dir behind.
  for dir in "$(state_dir "$1")" "$state_root"/*; do
    [ -f "$dir/pid" ] || continue
    kill -0 "$(cat "$dir/pid")" 2>/dev/null || continue
    if [ "$(cat "$dir/pane")" = "$1" ] || [ "$(cat "$dir/agent")" = "$1" ]; then
      printf '%s' "$dir"
      return
    fi
  done
}

# The ID of the Hunk session of the pane with state dir $1. Empty if Hunk did
# not register one, for example for a very large diff.
session_id() {
  hunk_pid=$(pgrep -P "$(cat "$1/pid")" -x hunk) || return 0
  hunk session list --json |
    jq -r --argjson pid "$hunk_pid" '.sessions[] | select(.pid == $pid) | .sessionId'
}

# The commit where the diff of the pane with state dir $1 starts. HEAD if the
# branch has no parent or no commits, so the diff has the uncommitted changes.
resolve_base() (
  cd "$(cat "$1/repo")" || exit 1
  trunk=
  [ ! -f "$1/stack" ] || trunk=--trunk
  # $trunk is unquoted: an empty value is no argument.
  parent=$("$bin/git-diff-context.sh" --parent-only $trunk 2>/dev/null | sed -n 's/^parent: //p')
  git merge-base "${parent:-HEAD}" HEAD
)

# Gives the open session of the pane with state dir $1 a new base, if it moved.
sync_base() {
  base=$(resolve_base "$1") || return 0
  [ "$base" != "$(cat "$1/base")" ] || return 0
  session=$(session_id "$1")
  [ -n "$session" ] || return 0
  hunk session reload "$session" --source "$(cat "$1/repo")" -- diff "$base" >/dev/null 2>&1 &&
    printf '%s\n' "$base" >"$1/base"
}

follow_base() {
  head=$(git rev-parse HEAD)
  while sleep 3; do
    new_head=$(git rev-parse HEAD 2>/dev/null) || continue
    [ "$new_head" != "$head" ] || continue
    # A rebase moves HEAD through commits that are not the final state.
    git_dir=$(git rev-parse --absolute-git-dir)
    [ ! -d "$git_dir/rebase-merge" ] && [ ! -d "$git_dir/rebase-apply" ] || continue
    head=$new_head
    sync_base "$1"
  done
}

# The user comments of session $2 that are new or changed since the last send
# from the pane with state dir $1, as a JSON array.
unsent_comments() {
  [ -f "$1/sent.json" ] || echo '{}' >"$1/sent.json"
  hunk session comment list "$2" --type user --json |
    jq -c --slurpfile sent "$1/sent.json" '[.comments[] | select($sent[0][.noteId] != .body)]'
}

# The comments $2, a JSON array, of session $1 as a prompt.
comments_text() {
  printf '%s' "$2" | jq -r --arg session "$1" '
    def lines: if .[0] == .[1] then "\(.[0])" else "\(.[0])-\(.[1])" end;
    def location: "`\(.filePath):"
      + (if .newRange then (.newRange | lines) else (.oldRange | lines) + " (old side)" end) + "`";
    "I reviewed your code in Hunk and have the following comments. Please address them.\n\n"
    + "Answer each comment in its thread, not here. Run this once for each comment, when it is done:\n"
    + "`hunk session comment add \($session) --reply-to <id> --author <your name> --summary <reply>`\n\n"
    + (to_entries | map("\(.key + 1). \(.value | location) (id `\(.value.noteId)`"
        + (if .value.parentId then ", a reply to `\(.value.parentId)`" else "" end)
        + ") - \(.value.body)") | join("\n"))'
}

send_failed() {
  # Also stderr: a Rex action has no terminal for the notification, and shows stderr.
  printf 'Hunk comments not sent: %s\n' "$1" >&2
  "$mux" notify "Hunk comments not sent" "$1" 2>/dev/null
  exit 1
}

# The pane closes when this script exits. Wait, so the error stays readable.
fail() {
  printf '%s\n\nPress Enter to close.' "$1" >&2
  read -r _
  exit 1
}

case $1 in
  branch | stack)
    active=${2:-}
    [ -n "$active" ] || exit 0
    dir=$(hunk_pane_dir "$active")
    if [ -n "$dir" ]; then
      if [ "$1" = stack ]; then touch "$dir/stack"; else rm -f "$dir/stack"; fi
      sync_base "$dir"
      exec "$mux" pane-zoom "$(cat "$dir/pane")" on
    fi
    cwd=$("$mux" pane-cwd "$active")
    split=$("$mux" tab-split "$active" "${cwd:-$PWD}" --focus \
      --run "exec '$0' pane '$active' '$1'") || exit 1
    exec "$mux" pane-zoom "$split" on
    ;;

  pane)
    # With no pane ID, the state dir is the root, and the EXIT trap removes it.
    pane=$("$mux" pane-current) || fail "Cannot find the pane of this Hunk"
    git rev-parse --git-dir >/dev/null 2>&1 || fail "$PWD is not in a git repo"
    dir=$(state_dir "$pane")
    rm -rf "$dir"
    mkdir -p "$dir" || fail "Cannot create $dir"
    trap '{ kill "$follower"; wait "$follower"; } 2>/dev/null; rm -rf "$dir"' EXIT
    printf '%s\n' "$2" >"$dir/agent"
    printf '%s\n' "$pane" >"$dir/pane"
    printf '%s\n' "$PWD" >"$dir/repo"
    [ "${3:-}" != stack ] || touch "$dir/stack"
    base=$(resolve_base "$dir") || fail "Cannot find the start of the diff in $PWD"
    printf '%s\n' "$base" >"$dir/base"
    # Last: the other commands use the dir only when it has a live PID.
    printf '%s\n' "$$" >"$dir/pid"
    follow_base "$dir" >/dev/null 2>&1 &
    follower=$!
    hunk diff "$base" --watch 2>"$dir/stderr" || fail "$(cat "$dir/stderr")"
    ;;

  send)
    [ -n "${2:-}" ] || exit 0
    dir=$(hunk_pane_dir "$2")
    [ -n "$dir" ] || exit 0
    session=$(session_id "$dir")
    [ -n "$session" ] || send_failed "Hunk has no session. The diff can be too large."
    new=$(unsent_comments "$dir" "$session") || send_failed "Cannot read the comments"
    if [ "$new" != "[]" ]; then
      err=$("$mux" agent-prompt "$(cat "$dir/agent")" "$(comments_text "$session" "$new")" \
        2>&1 >/dev/null) || send_failed "$err"
      jq --argjson new "$new" '. + ($new | map({(.noteId): .body}) | add)' "$dir/sent.json" \
        >"$dir/sent.tmp" && mv "$dir/sent.tmp" "$dir/sent.json"
    fi
    exec "$mux" pane-zoom "$(cat "$dir/pane")" off
    ;;

  *)
    echo "usage: hunk.sh branch | stack | send <pane>" >&2
    exit 2
    ;;
esac
