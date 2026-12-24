#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/herdr.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

# Fake herdr: logs each call on one line, with "|" for newlines in the arguments. Prints
# $MOCK_OUT, default {}. MOCK_FAIL=1 prints an error to stderr and exits 1. MOCK_ERROR prints its
# value to stderr and exits 1. For the subcommand "pane get", MOCK_OUT_pane_get replaces MOCK_OUT,
# and MOCK_FAIL_pane_get=1 prints a JSON error and exits 1.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/herdr" <<'EOF'
#!/bin/sh
printf 'herdr %s' "$*" | tr '\n' '|' >>"$MOCK_LOG"; echo >>"$MOCK_LOG"
if [ -n "${MOCK_FAIL:-}" ]; then echo 'herdr: pane w1:p9 not found' >&2; exit 1; fi
if [ -n "${MOCK_ERROR:-}" ]; then printf '%s\n' "$MOCK_ERROR" >&2; exit 1; fi
command=$(printf '%s_%s' "$1" "${2:-}" | tr -c 'A-Za-z0-9_' _)
eval "failed=\${MOCK_FAIL_$command:-} out=\${MOCK_OUT_$command:-}"
if [ -n "$failed" ]; then
  printf '{"error":{"code":"pane_not_found","message":"pane %s not found"}}\n' "$3" >&2; exit 1
fi
if [ -n "$out" ]; then printf '%s\n' "$out"; else printf '%s\n' "${MOCK_OUT:-{\}}"; fi
EOF
chmod +x "$tmp/bin/herdr"

# Fake nc: logs its stdin as "nc <stdin>" and prints $MOCK_NC_OUT, default {}.
cat >"$tmp/bin/nc" <<'EOF'
#!/bin/sh
printf 'nc %s\n' "$(cat)" >>"$MOCK_LOG"
printf '%s\n' "${MOCK_NC_OUT:-{\}}"
EOF
chmod +x "$tmp/bin/nc"
export PATH="$tmp/bin:$PATH" MOCK_LOG="$tmp/calls.log"

# Usage: operation NAME CALLS OUTPUT MOCK_OUT -- ARGUMENTS. Runs the script with ARGUMENTS and
# checks the herdr calls and the output.
operation() {
  local name=$1 calls=$2 output=$3 mock=$4 out code
  shift 5
  : >"$MOCK_LOG"
  out=$(MOCK_OUT=$mock "$script" "$@" 2>&1); code=$?
  check "$name: exit 0" 0 "$code"
  check "$name: herdr calls" "$calls" "$(cat "$MOCK_LOG")"
  check "$name: output" "$output" "$out"
}

operation pane-current "herdr pane current --current" "w1:p1" \
  '{"result":{"pane":{"pane_id":"w1:p1"}}}' -- pane-current

operation "pane-cwd with a foreground cwd" "herdr pane get w1:p1" "/repo/wt" \
  '{"result":{"pane":{"cwd":"/repo","foreground_cwd":"/repo/wt"}}}' -- pane-cwd w1:p1

operation "pane-cwd with no foreground cwd" "herdr pane get w1:p1" "/repo" \
  '{"result":{"pane":{"cwd":"/repo"}}}' -- pane-cwd w1:p1

operation "pane-send types the text with no bracketed paste" "herdr pane send-text w1:p1 :e
herdr pane send-keys w1:p1 enter" "" '{}' -- pane-send w1:p1 :e

operation "pane-zoom on" "herdr pane zoom w1:p1 --on" "" '{}' -- pane-zoom w1:p1 on

operation "pane-zoom off" "herdr pane zoom w1:p1 --off" "" '{}' -- pane-zoom w1:p1 off

operation workspace-label "herdr workspace get w1" "repo/feat" \
  '{"result":{"workspace":{"label":"repo/feat"}}}' -- workspace-label w1

operation workspace-rename "herdr workspace rename w1 repo/AB-1 feat" "" '{}' \
  -- workspace-rename w1 "repo/AB-1 feat"

operation "worktree-list leaves out prunable worktrees and prints an empty workspace for a closed one" \
  "herdr worktree list --cwd /repo" $'main\t/repo\tw1\nfeat\t/wt/feat\t' \
  '{"result":{"worktrees":[
    {"branch":"main","path":"/repo","open_workspace_id":"w1","is_prunable":false},
    {"branch":"feat","path":"/wt/feat","open_workspace_id":null,"is_prunable":false},
    {"branch":"gone","path":"/wt/gone","open_workspace_id":null,"is_prunable":true}]}}' \
  -- worktree-list /repo

operation agent-prompt "herdr agent prompt w1:p1 line 1|line 2" "" '{}' \
  -- agent-prompt w1:p1 $'line 1\nline 2'

operation notify "herdr notification show Title --body the body --sound request" "" '{}' \
  -- notify Title "the body"

: >"$MOCK_LOG"
err=$("$script" pane-teleport w1:p1 2>&1 >/dev/null); code=$?
check "an unknown operation: exit 1" 1 "$code"
check "an unknown operation: error" "mux/herdr: unknown operation: pane-teleport" "$err"
check "an unknown operation: no herdr call" "" "$(cat "$MOCK_LOG")"

err=$(MOCK_FAIL=1 "$script" pane-current 2>&1 >/dev/null); code=$?
check "a failed herdr call: exit 1" 1 "$code"
check "a failed herdr call: herdr stderr" "herdr: pane w1:p9 not found" "$err"

err=$(MOCK_ERROR='{"error":{"code":"pane_not_found","message":"pane nope not found"}}' \
  "$script" pane-current 2>&1 >/dev/null); code=$?
check "a herdr JSON error: exit 1 and the message" "1 pane nope not found" "$code $err"

export TMPDIR=$tmp HERDR_SOCKET_PATH=$tmp/herdr.sock \
  MOCK_OUT_pane_get='{"result":{"pane":{"tab_id":"w1:t1"}}}' \
  MOCK_OUT_pane_split='{"result":{"pane":{"pane_id":"w1:p9"}}}' \
  MOCK_OUT_pane_move='{"result":{"move_result":{"pane":{"tab_id":"w1:t5"}}}}'
lock=$tmp/tab-split/w1_t1.lock

leaf() { printf '{"type":"pane","pane_id":"%s"}' "$1"; }
node() { printf '{"type":"split","direction":"%s","ratio":%s,"first":%s,"second":%s}' "$@"; }
# Usage: layout ZOOMED ROOT. The pane w1:p1 has focus.
layout() {
  printf '{"id":"rpc","result":{"type":"layout_export","layout":{"tab_id":"w1:t1","zoomed":%s,"focused_pane_id":"w1:p1","root":%s}}}' \
    "$1" "$2"
}
alone=$(layout false "$(leaf w1:p1)")
# w1:p1 | (w1:p2 / w1:p3)
mixed=$(layout false "$(node right 0.3 "$(leaf w1:p1)" "$(node down 0.6 "$(leaf w1:p2)" "$(leaf w1:p3)")")")
export_call='nc {"id":"rpc","method":"layout.export","params":{"tab_id":"w1:t1"}}'
focus_call() { printf 'nc {"id":"rpc","method":"pane.focus","params":{"pane_id":"%s"}}' "$1"; }
mixed_moves="herdr pane move w1:p2 --new-tab --label tab-split --no-focus
herdr pane move w1:p3 --tab w1:t5 --split right --no-focus
herdr pane split --pane w1:p1 --direction right --ratio 0.6666666666666666 --cwd /r --no-focus
herdr pane move w1:p2 --tab w1:t1 --split right --target-pane w1:p1 --ratio 0.3 --no-focus
herdr pane move w1:p3 --tab w1:t1 --split down --target-pane w1:p2 --ratio 0.6 --no-focus"

MOCK_NC_OUT=$alone operation "tab-split with one pane" "herdr pane get w1:p1
$export_call
herdr pane split --pane w1:p1 --direction right --ratio 0.5 --cwd /my repo --no-focus
$(focus_call w1:p1)" "w1:p9" '{}' -- tab-split w1:p1 "/my repo"

MOCK_NC_OUT=$mixed operation "tab-split with a | (b / c) and --focus" "herdr pane get w1:p1
$export_call
$mixed_moves
$(focus_call w1:p9)" "w1:p9" '{}' -- tab-split w1:p1 /r --focus

MOCK_NC_OUT=$mixed MOCK_OUT_plugin_pane='{"result":{"plugin_pane":{"pane":{"pane_id":"w1:p8"}}}}' \
  operation "tab-split with --run" "herdr pane get w1:p1
$export_call
herdr pane move w1:p2 --new-tab --label tab-split --no-focus
herdr pane move w1:p3 --tab w1:t5 --split right --no-focus
herdr plugin pane open --plugin local.mux --entrypoint run --placement split --target-pane w1:p1 --direction right --cwd /r --env MUX_COMMAND=exec nvim 'a b' --no-focus
herdr pane rename w1:p8 nvim
nc {\"id\":\"rpc\",\"method\":\"layout.set_split_ratio\",\"params\":{\"tab_id\":\"w1:t1\",\"path\":[],\"ratio\":0.6666666666666666}}
herdr pane move w1:p2 --tab w1:t1 --split right --target-pane w1:p1 --ratio 0.3 --no-focus
herdr pane move w1:p3 --tab w1:t1 --split down --target-pane w1:p2 --ratio 0.6 --no-focus
$(focus_call w1:p8)" "w1:p8" '{}' -- tab-split w1:p1 /r --focus --run "exec nvim 'a b'"

MOCK_NC_OUT=$(layout true "$(leaf w1:p1)") operation "tab-split in a zoomed tab" \
  "herdr pane get w1:p1
$export_call
herdr pane zoom w1:p1 --off
herdr pane split --pane w1:p1 --direction right --ratio 0.5 --cwd /r --no-focus
$(focus_call w1:p1)" "w1:p9" '{}' -- tab-split w1:p1 /r

mkdir -p "${lock%/*}" && ln -s $$ "$lock"
: >"$MOCK_LOG"
err=$(MOCK_NC_OUT=$alone "$script" tab-split w1:p1 /r 2>&1 >/dev/null); code=$?
check "tab-split while another run holds the lock: exit 1 and the message" \
  "1 mux/herdr: tab-split already runs in this tab" "$code $err"
check "tab-split while another run holds the lock: no change" "herdr pane get w1:p1" \
  "$(cat "$MOCK_LOG")"
check "tab-split while another run holds the lock: the lock stays" "$$" "$(readlink "$lock")"
rm -f "$lock"

ln -s 999999 "$lock"
MOCK_NC_OUT=$alone operation "tab-split with the lock of a dead run" "herdr pane get w1:p1
$export_call
herdr pane split --pane w1:p1 --direction right --ratio 0.5 --cwd /r --no-focus
$(focus_call w1:p1)" "w1:p9" '{}' -- tab-split w1:p1 /r
check "tab-split with the lock of a dead run: no lock after the run" "no lock" \
  "$([ -L "$lock" ] && echo lock || echo no lock)"

: >"$MOCK_LOG"
err=$(MOCK_NC_OUT=$mixed MOCK_FAIL_pane_move=1 "$script" tab-split w1:p1 /r 2>&1 >/dev/null)
code=$?
check "tab-split with a failed first move: exit 1 and the herdr message" \
  "1 mux/herdr: pane w1:p2 not found" "$code $err"
check "tab-split with a failed first move: no notification, no other call" "herdr pane get w1:p1
$export_call
herdr pane move w1:p2 --new-tab --label tab-split --no-focus" "$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
err=$(MOCK_NC_OUT=$mixed MOCK_FAIL_pane_split=1 "$script" tab-split w1:p1 /r 2>&1 >/dev/null)
code=$?
check "tab-split with a failed split after the park: exit 1" 1 "$code"
check "tab-split with a failed split after the park: a notification and no other call" \
  "herdr pane get w1:p1
$export_call
herdr pane move w1:p2 --new-tab --label tab-split --no-focus
herdr pane move w1:p3 --tab w1:t5 --split right --no-focus
herdr pane split --pane w1:p1 --direction right --ratio 0.6666666666666666 --cwd /r --no-focus
herdr notification show tab-split failed --body pane --pane not found. The other panes are in the tab-split tab. --sound request" \
  "$(cat "$MOCK_LOG")"
check "tab-split with a failed split after the park: no lock after the run" "no lock" \
  "$([ -L "$lock" ] && echo lock || echo no lock)"

exit $fail
