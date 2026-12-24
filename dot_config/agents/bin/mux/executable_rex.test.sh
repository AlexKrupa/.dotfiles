#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/rex.sh"
tmp=$(cd "$(mktemp -d)" && pwd -P) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

# Fake rex: logs each call on one line, with "|" for newlines in the arguments. Prints
# $MOCK_OUT, default {}. MOCK_FAIL=1 prints an error to stderr and exits 3, as rex does.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/rex" <<'EOF'
#!/bin/sh
printf 'rex %s' "$*" | tr '\n' '|' >>"$MOCK_LOG"; echo >>"$MOCK_LOG"
if [ -n "${MOCK_FAIL:-}" ]; then echo 'Error: block target "b9" not found' >&2; exit 3; fi
if [ -n "${MOCK_OUT:-}" ]; then printf '%s\n' "$MOCK_OUT"; else echo '{}'; fi
EOF
chmod +x "$tmp/bin/rex"
unset REX_BIN_DIR
export PATH="$tmp/bin:$PATH" MOCK_LOG="$tmp/calls.log" REX_SESSION=s1 REX_BLOCK=b1 \
  XDG_STATE_HOME=$tmp/state

# Usage: operation NAME CALLS OUTPUT MOCK_OUT -- ARGUMENTS. Runs the script with ARGUMENTS and
# checks the rex calls and the output.
operation() {
  local name=$1 calls=$2 output=$3 mock=$4 out code
  shift 5
  : >"$MOCK_LOG"
  out=$(MOCK_OUT=$mock "$script" "$@" 2>&1); code=$?
  check "$name: exit 0" 0 "$code"
  check "$name: rex calls" "$calls" "$(cat "$MOCK_LOG")"
  check "$name: output" "$output" "$out"
}

operation pane-current "" "b1" '{}' -- pane-current

operation "pane-cwd with a foreground process" "rex block call -b b1 process" "/repo/wt" \
  '{"foreground":{"name":"claude","cwd":"/repo/wt"}}' -- pane-cwd b1

operation "pane-cwd with no foreground cwd decodes the reported directory" \
  "rex block call -b b1 process
rex block call -b b1 pwd" "/my repo/50%" \
  '{"foreground":null,"pwd":"file://host.local/my%20repo/50%25"}' -- pane-cwd b1

operation "tab-split" "rex split -b b1 --split right --cwd /r --focus=true --json" \
  "b2" '{"anchor_id":"b1","block_ids":["b2"]}' -- tab-split b1 /r --focus

operation "tab-split --run runs the command in the shell of the new pane" \
  "rex split -b b1 --split right --cwd /r --focus=true --json
rex block call -b b2 pwd
rex send -b b2 exec tuicr
rex send-key -b b2 enter" "b2" '{"block_ids":["b2"],"pwd":"file://host/r"}' \
  -- tab-split b1 /r --focus --run "exec tuicr"

operation "pane-send with no wait for a shell" "rex send -b b1 :e
rex send-key -b b1 enter" "" '{}' -- pane-send b1 :e

operation "pane-zoom on" "rex zoom -b b1 --on" "" '{}' -- pane-zoom b1 on

operation "pane-zoom off" "rex zoom -b b1 --off" "" '{}' -- pane-zoom b1 off

operation workspace-label "rex session inspect s2 --json" "repo/feat" '{"label":"repo/feat"}' \
  -- workspace-label s2

operation workspace-rename "rex session rename s2 repo/AB-1 feat" "" '{}' \
  -- workspace-rename s2 "repo/AB-1 feat"

# The notification goes to the terminal, so `script` gives the script a terminal. The terminal
# also echoes the end of stdin.
out=$(script -q /dev/null "$script" notify "Title" $'the\tbody\nline' </dev/null \
  | perl -0ne 'print $1 if /(\e\]9;[^\a]*\a)/')
check "notify: OSC 9 with title and body on the terminal" $'\e]9;Title: the body line\a' "$out"

for name in pane-teleport; do
  : >"$MOCK_LOG"
  err=$("$script" "$name" b1 2>&1 >/dev/null); code=$?
  check "$name: exit 1" 1 "$code"
  check "$name: error" "mux/rex: unknown operation: $name" "$err"
  check "$name: no rex call" "" "$(cat "$MOCK_LOG")"
done

err=$(MOCK_FAIL=1 "$script" workspace-label s2 2>&1 >/dev/null); code=$?
check "a failed rex call: exit 1" 1 "$code"
check "a failed rex call: rex stderr" 'Error: block target "b9" not found' "$err"

# A second fake rex answers from files in $MOCK_DIR:
# - <block>.<method>: the output of `block call -b <block> <method>`, default {}
# `ls --json` prints $MOCK_SESSIONS. `split` gives the block b2.
mock=$tmp/mock
mkdir -p "$mock"
cat >"$tmp/bin/rex" <<'EOF'
#!/bin/bash
printf 'rex %s' "$*" | tr '\n' '|' >>"$MOCK_LOG"; echo >>"$MOCK_LOG"
if [ -n "${MOCK_SESSION_SCOPE:-}" ] && [ -n "${REX_SESSION:-}" ]; then
  echo 'Error: block target "b9" not found' >&2
  exit 3
fi
case "$1 $2" in
  "ls --json") printf '%s\n' "$MOCK_SESSIONS" ;;
  "split -b") echo '{"block_ids":["b2"]}' ;;
  "block call") if [ -f "$MOCK_DIR/$4.$5" ]; then cat "$MOCK_DIR/$4.$5"; else echo '{}'; fi ;;
  *) echo '{}' ;;
esac
EOF
chmod +x "$tmp/bin/rex"
export MOCK_DIR=$mock

status() { # status <state>: a program_status result
  printf '{"records":[{"state":"%s","app":"claude-code","effective_app":"claude-code"}]}\n' "$1"
}
reset_mock() { rm -f "$mock"/*; : >"$MOCK_LOG"; }

# With REX_SESSION, the rex CLI finds only the blocks of that session. A new worktree session is
# another session.
reset_mock
err=$(MOCK_SESSION_SCOPE=1 "$script" pane-zoom b9 on 2>&1); code=$?
check "an operation reaches a block of another session than REX_SESSION" "0 " "$code $err"

reset_mock
(sleep 1; echo '{"pwd":"file://host/repo"}' >"$mock/b2.pwd") &
SECONDS=0
"$script" tab-split b1 /r --run 'exec tuicr' >/dev/null; code=$?
check "tab-split --run waits until the shell of the new pane reports its directory: exit 0" 0 "$code"
check "tab-split --run waits until the shell of the new pane reports its directory: send after the wait" \
  "yes rex send -b b2 exec tuicr" \
  "$([ "$SECONDS" -ge 1 ] && echo yes || echo no) $(grep '^rex send ' "$MOCK_LOG")"

reset_mock
MUX_PANE_READY_SECONDS=1 "$script" tab-split b1 /r --run ls >/dev/null; code=$?
check "tab-split --run sends after the wait also with no reported directory: exit 0" 0 "$code"
check "tab-split --run sends after the wait also with no reported directory: send" \
  "rex send -b b2 ls" "$(grep '^rex send ' "$MOCK_LOG")"

reset_mock
status idle >"$mock/b1.program_status"
out=$("$script" agent-prompt b1 $'line 1\nline 2\e[201~' 2>&1); code=$?
check "agent-prompt pastes the text with no ESC, then presses enter: exit 0" 0 "$code"
check "agent-prompt pastes the text with no ESC, then presses enter: rex calls" \
  "$(printf 'rex block call -b b1 program_status\nrex send -b b1 \033[200~line 1|line 2[201~\033[201~\nrex send-key -b b1 enter')" \
  "$(cat "$MOCK_LOG")"

reset_mock
echo '{"records":[]}' >"$mock/b1.program_status"
err=$("$script" agent-prompt b1 hi 2>&1 >/dev/null); code=$?
check "agent-prompt in a pane with no agent: exit 1 and no send" "1 mux/rex: no agent in b1 0" \
  "$code $err $(grep -c '^rex send' "$MOCK_LOG")"

reset_mock
status blocked >"$mock/b1.program_status"
err=$("$script" agent-prompt b1 hi 2>&1 >/dev/null); code=$?
check "agent-prompt to a blocked agent: exit 1 and no send" \
  "1 mux/rex: the agent in b1 waits for an answer 0" "$code $err $(grep -c '^rex send' "$MOCK_LOG")"

# With a real git repo. The repo name is the folder name of the main worktree.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
repo=$tmp/my-repo
git init -q -b main "$repo"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
for branch in AB-1/new-thing feat gone; do
  git -C "$repo" worktree add -q -b "$branch" "$tmp/worktrees/$branch"
done
rm -rf "$tmp/worktrees/gone"
export MOCK_SESSIONS='{"sessions":[{"session_id":"s1","label":"my-repo"},{"session_id":"s3","label":"my-repo/feat"}]}'
expected=$'main\t$tmp/my-repo\ts1\nAB-1/new-thing\t$tmp/worktrees/AB-1/new-thing\t\nfeat\t$tmp/worktrees/feat\ts3'

out=$("$script" worktree-list "$repo" 2>&1); code=$?
check "worktree-list: exit 0" 0 "$code"
check "worktree-list prints the session of an open worktree and of the main worktree, no prunable worktree" \
  "$expected" "${out//$tmp/\$tmp}"

out=$("$script" worktree-list "$tmp/worktrees/feat" 2>&1)
check "worktree-list from a linked worktree: the same output" "$expected" "${out//$tmp/\$tmp}"

"$script" worktree-list "$tmp" >/dev/null 2>&1; code=$?
check "worktree-list outside a repo: exit 1" 1 "$code"

exit $fail
