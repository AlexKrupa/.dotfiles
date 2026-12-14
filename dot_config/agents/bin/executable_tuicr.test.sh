#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P) || exit 1
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

# The script runs the mux.sh in its own folder, so the copy gets a fake beside it. The fake logs
# each call on one line. tab-split gives the pane S. agent-prompt writes the text to
# $MOCK_PROMPT, or with MOCK_PROMPT_FAIL prints it to stderr and exits 1. pane-current gives
# $MOCK_PANE, and fails when it is empty.
mkdir -p "$tmp/script" "$tmp/bin" "$tmp/tuicr-bin"
cp "$here/tuicr.sh" "$tmp/script/tuicr.sh"
script=$tmp/script/tuicr.sh
cat >"$tmp/script/mux.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$MOCK_LOG"
case $1 in
  pane-cwd) echo /cwd ;;
  tab-split) echo S ;;
  pane-current) [ -n "${MOCK_PANE:-}" ] || { echo "mux: not in herdr or Rex" >&2; exit 4; }
    echo "$MOCK_PANE" ;;
  agent-prompt)
    if [ -n "${MOCK_PROMPT_FAIL:-}" ]; then echo "$MOCK_PROMPT_FAIL" >&2; exit 1; fi
    printf '%s' "$3" >"$MOCK_PROMPT" ;;
esac
EOF
chmod +x "$tmp/script/mux.sh"

# `tuicr review comments` prints $MOCK_COMMENTS. With MOCK_MR_FAIL, `tuicr mr` prints it to
# stderr and exits 1. The tuicr of a pane is a symlink to sleep with
# the name tuicr, because `send` finds it with `pgrep -x tuicr`. macOS kills a copy of sleep.
cat >"$tmp/bin/tuicr" <<'EOF'
#!/bin/sh
if [ "$1" = mr ] && [ -n "${MOCK_MR_FAIL:-}" ]; then echo "$MOCK_MR_FAIL" >&2; exit 1; fi
if [ "$1" = --file ]; then printf 'tuicr %s\n' "$*" >>"$MOCK_LOG"; exit 0; fi
printf '%s\n' "$MOCK_COMMENTS"
EOF
chmod +x "$tmp/bin/tuicr"
printf '#!/bin/sh\ncat >"$MOCK_CLIPBOARD"\n' >"$tmp/bin/pbcopy"
chmod +x "$tmp/bin/pbcopy"
ln -s /bin/sleep "$tmp/tuicr-bin/tuicr"

export PATH="$tmp/bin:$PATH" HOME=$tmp/home TMPDIR=$tmp/t XDG_STATE_HOME=$tmp/state \
  MOCK_LOG=$tmp/calls.log MOCK_PROMPT=$tmp/prompt MOCK_CLIPBOARD=$tmp/clipboard
mkdir -p "$TMPDIR" "$HOME/Library/Application Support/tuicr/reviews" "$tmp/repo"

# The parent is feature-a, or origin/main with --trunk. With MOCK_CONTEXT_FAIL, it prints the error
# and exits 1.
mkdir -p "$HOME/.config/agents/bin"
cat >"$HOME/.config/agents/bin/git-diff-context.sh" <<'EOF2'
#!/bin/sh
if [ -n "${MOCK_CONTEXT_FAIL:-}" ]; then echo "$MOCK_CONTEXT_FAIL"; exit 1; fi
case $* in *--trunk*) echo "parent: origin/main" ;; *) echo "parent: feature-a" ;; esac
EOF2
chmod +x "$HOME/.config/agents/bin/git-diff-context.sh"

# Usage: branch_pane PANE AGENT. Makes the state dir of a `branch` pane with a live tuicr child.
branch_pane() {
  local dir=$TMPDIR/tuicr-panes/$1
  "$tmp/tuicr-bin/tuicr" 30 &
  local tuicr_pid=$!
  mkdir -p "$dir"
  printf '%s\n' "$2" >"$dir/agent"
  printf '%s\n' "$tmp/repo" >"$dir/repo"
  printf '%s\n' "$$" >"$dir/pid"
  printf '{"sessions":[{"pid":%s,"slug":"s1"}]}\n' "$tuicr_pid" \
    >"$HOME/Library/Application Support/tuicr/reviews/active_sessions.json"
}

: >"$MOCK_LOG"
"$script" branch A; code=$?
check "branch opens a zoomed tuicr pane next to the active pane" "0
pane-cwd A
tab-split A /cwd --focus --run exec '$script' pane 'A' 'branch'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
"$script" stack A; code=$?
check "stack opens a zoomed tuicr pane in stack mode" "0
pane-cwd A
tab-split A /cwd --focus --run exec '$script' pane 'A' 'stack'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
"$script" mr A; code=$?
check "mr opens a tuicr pane for the MR of the branch, not zoomed" "0
pane-cwd A
tab-split A /cwd --focus --run exec '$script' mr-pane" "$code
$(cat "$MOCK_LOG")"

err=$(MOCK_MR_FAIL="no MR for branch x" "$script" mr-pane </dev/null 2>&1); code=$?
check "mr-pane with no MR: exit 1 and the error stays on screen" \
  "1 no MR for branch x

Press Enter to close." "$code $err"

mkdir -p "$TMPDIR/tuicr-panes/other"
: >"$MOCK_LOG"
"$script" pane A </dev/null 2>/dev/null; code=$?
check "pane with no pane ID: exit 1, the state of other panes stays" "1 yes" \
  "$code $([ -d "$TMPDIR/tuicr-panes/other" ] && echo yes || echo no)"

branch_pane B A
export MOCK_COMMENTS='[{"id":"c1","location":"review","content":"Fix it"}]'
: >"$MOCK_LOG"
"$script" send B; code=$?
check "send gives the new comments to the agent, clears them, and unzooms the pane: exit 0" 0 "$code"
check "send gives the new comments to the agent, clears them, and unzooms the pane: calls" \
  "agent-prompt A I reviewed your code and have the following comments. Please address them.

1. Fix it
pane-send B :clearc
pane-send B :w
pane-zoom B off" "$(cat "$MOCK_LOG")"

rm -f "$MOCK_PROMPT"
: >"$MOCK_LOG"
"$script" send B; code=$?
check "send of comments that were sent before: no prompt" "0 no" \
  "$code $([ -f "$MOCK_PROMPT" ] && echo yes || echo no)"

export MOCK_COMMENTS='[{"id":"c1","location":"review","content":"Fix it"},{"id":"c2","location":"a.kt:3","content":"Rename"}]'
: >"$MOCK_LOG"
err=$(MOCK_PROMPT_FAIL="mux/rex: no agent in A" "$script" send B 2>&1); code=$?
check "a failed send: exit 1 and the error on stderr" \
  "1 tuicr comments not sent: mux/rex: no agent in A" "$code $err"
check "a failed send: a notification with the error, and the comments stay" \
  "notify tuicr comments not sent mux/rex: no agent in A" "$(grep '^notify\|^pane-send' "$MOCK_LOG")"

: >"$MOCK_LOG"
"$script" send B; code=$?
check "after a failed send, the next send gives the comment again" "0
1. \`a.kt:3\` - Rename" "$code
$(sed -n '$p' "$MOCK_PROMPT")"

: >"$MOCK_LOG"
"$script" file A /abs/a.kt 42; code=$?
check "file opens a zoomed tuicr pane for the file next to the active pane" "0
pane-cwd A
tab-split A /cwd --focus --run exec '$script' file-pane 'A' '/abs/a.kt' '42'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
MOCK_PANE=F "$script" file-pane A /abs/a.kt 42 </dev/null; code=$?
check "file-pane opens tuicr at the line" "0
tuicr --file /abs/a.kt --line 42" "$code
$(grep '^tuicr' "$MOCK_LOG")"

: >"$MOCK_LOG"
MOCK_PANE=F "$script" file-pane A /abs/a.kt '' </dev/null; code=$?
check "file-pane with no line opens tuicr at the top" "0
tuicr --file /abs/a.kt" "$code
$(grep '^tuicr' "$MOCK_LOG")"

# Usage: file_pane PANE AGENT. A `branch` pane state dir, marked as a `file` pane.
file_pane() {
  branch_pane "$1" "$2"
  printf '%s\n' /abs/a.kt >"$TMPDIR/tuicr-panes/$1/file"
}

# `send` finds the tuicr by its parent, the test shell. One tuicr at a time.
kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
file_pane F C
export MOCK_COMMENTS='[{"id":"c3","location":"a.kt:42","content":"Why?"}]'
: >"$MOCK_LOG"
"$script" send F; code=$?
check "send from a file pane asks about the code" "0
I have the following comments and questions about the code.

1. \`a.kt:42\` - Why?" "$code
$(cat "$MOCK_PROMPT")"

: >"$MOCK_LOG"
"$script" branch C; code=$?
check "branch from an agent with only a file pane opens a new branch pane" "0
pane-cwd C
tab-split C /cwd --focus --run exec '$script' pane 'C' 'branch'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
"$script" branch F; code=$?
check "branch from a file pane opens a branch pane for its agent" "0
pane-cwd C
tab-split C /cwd --focus --run exec '$script' pane 'C' 'branch'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
branch_pane P D
export MOCK_COMMENTS='[]'
"$script" stack D; code=$?
check "stack from the agent of an open branch pane switches it to stack mode and refreshes it" \
  "0 yes yes" "$code $([ -f "$TMPDIR/tuicr-panes/P/stack" ] && echo yes || echo no) \
$([ -f "$TMPDIR/tuicr-panes/P/refresh" ] && echo yes || echo no)"

wait 2>/dev/null
branch_pane P D
rm -f "$TMPDIR/tuicr-panes/P/refresh"
"$script" branch D; code=$?
check "branch from the agent of an open stack pane switches it back to branch mode" \
  "0 no yes" "$code $([ -f "$TMPDIR/tuicr-panes/P/stack" ] && echo yes || echo no) \
$([ -f "$TMPDIR/tuicr-panes/P/refresh" ] && echo yes || echo no)"

# Usage: parent_pane PANE AGENT PARENT. A `branch` pane that tuicr.sh started with PARENT.
parent_pane() {
  branch_pane "$1" "$2"
  printf '%s\n' "$1" >"$TMPDIR/tuicr-panes/$1/pane"
  printf '%s\n' "$3" >"$TMPDIR/tuicr-panes/$1/parent"
  rm -f "$TMPDIR/tuicr-panes/$1/refresh"
}

wait 2>/dev/null
parent_pane P D feature-a
export MOCK_COMMENTS='[{"id":"c4","location":"review","content":"Unsent"}]'
: >"$MOCK_LOG"
"$script" branch D; code=$?
check "branch with the same parent types :e in the pane, keeps tuicr, and sends nothing" "0
pane-send P :e
no yes" "$code
$(cat "$MOCK_LOG")
$([ -f "$TMPDIR/tuicr-panes/P/refresh" ] && echo yes || echo no) \
$(pgrep -x tuicr >/dev/null && echo yes || echo no)"

kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
parent_pane P D origin/main
: >"$MOCK_LOG"
"$script" branch D; code=$?
check "branch with a new parent copies the unsent comments and restarts tuicr" "0
notify tuicr comments copied The new range hides the unsent comments. Paste them in the agent.
1. Unsent
yes" "$code
$(grep -v '^pane-cwd' "$MOCK_LOG")
$(sed -n '$p' "$MOCK_CLIPBOARD")
$([ -f "$TMPDIR/tuicr-panes/P/refresh" ] && echo yes || echo no)"

wait 2>/dev/null
parent_pane P D feature-a
MOCK_CONTEXT_FAIL="no parent" "$script" branch D; code=$?
check "branch with no parent restarts tuicr, so the pane shows the error" "0 yes" \
  "$code $([ -f "$TMPDIR/tuicr-panes/P/refresh" ] && echo yes || echo no)"

exit $fail
