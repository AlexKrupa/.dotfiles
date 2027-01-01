#!/usr/bin/env bash
# Checks watch.sh sweep with no herdr process involved.
set -u

cd "$(dirname "$0")" || exit 1
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

export LABELS_SNAPSHOT="$PWD/snapshot.json"
export LABELS_STATE="$tmp/state.json"
export LABELS_DRY=1
# `pane process-info` is a real call in a sweep, so mocks/herdr answers it from a fixture.
export PATH="$PWD/mocks:$PATH"
export HOME=/Users/tester

out=$(../watch.sh sweep)

check "sweep prints a rename for the idle tab" \
  "tab wA:t1 -> 1 • herdr" "$(grep '^tab wA:t1' <<<"$out")"
check "sweep prints a rename for the lazygit tab" \
  "tab wA:t4 -> 4 • lazygit" "$(grep '^tab wA:t4' <<<"$out")"
check "sweep prints no rename for the tab with no reading" \
  "" "$(grep '^tab wB:t3' <<<"$out")"
check "sweep numbers a workspace from its own slot" \
  "workspace wA -> idx=1" "$(grep '^workspace wA' <<<"$out")"
check "sweep leaves a workspace whose token already matches" \
  "" "$(grep '^workspace wB' <<<"$out")"
check "sweep clears the token of a workspace past the ninth slot" \
  "workspace wZ -> idx=" "$(grep '^workspace wZ' <<<"$out")"

check "sweep created the state file" \
  "herdr" "$(jq -r '.tabs["wA:t1"] // "null"' "$LABELS_STATE")"
check "sweep did not claim the manual tab" \
  "null" "$(jq -r '.tabs["wB:t2"] // "null"' "$LABELS_STATE")"

# LABELS_DRY never applies the renames, so a second sweep prints the same ones. Only the
# state file must stay stable.
before=$(cat "$LABELS_STATE")
../watch.sh sweep >/dev/null
check "state is stable across sweeps" "$before" "$(cat "$LABELS_STATE")"

check "missing state file is not fatal" "0" "$(
  rm -f "$LABELS_STATE"; ../watch.sh sweep >/dev/null 2>&1; echo $?)"

# A real apply, against the mock: one call per pane or workspace, with every token in it.
log="$tmp/calls.log"
LABELS_DRY='' HERDR_MOCK_LOG="$log" LABELS_STATE="$tmp/applied.json" \
  ../watch.sh sweep >/dev/null
jq '.result.snapshot.panes += [{pane_id: "wA:p6", tab_id: "wA:t3", agent: "codex",
  tokens: {session: "Review the diff"}}]' snapshot.json >"$tmp/two-agents.json"
jq '.result.snapshot.panes[-1].label = "mine"' "$tmp/two-agents.json" >"$tmp/labeled.json"
titles_log="$tmp/titles.log"
LABELS_SNAPSHOT="$tmp/two-agents.json" LABELS_DRY='' HERDR_MOCK_LOG="$titles_log" \
  LABELS_STATE="$tmp/titled.json" ../watch.sh sweep >/dev/null
check "apply sets a pane title" \
  "pane report-metadata wA:p6 --source labels --title Review the diff" \
  "$(grep '^pane report-metadata wA:p6' "$titles_log")"
LABELS_SNAPSHOT="$tmp/labeled.json" LABELS_DRY='' HERDR_MOCK_LOG="$titles_log" \
  LABELS_STATE="$tmp/titled.json" ../watch.sh sweep >/dev/null
check "apply clears a pane title" \
  "pane report-metadata wA:p6 --source labels --clear-title" \
  "$(grep '^pane report-metadata wA:p6' "$titles_log" | tail -n 1)"
check "apply clears a workspace token in one call" \
  "workspace report-metadata wZ --source labels --clear-token idx" \
  "$(grep '^workspace report-metadata wZ' "$log")"

jq '.result.snapshot.workspaces[1].tokens.watch_role = "mine"' snapshot.json >"$tmp/watched.json"
echo '{"mine": "M"}' >"$tmp/glyphs.json"
check "sweep puts the glyphs of the table in idx" "workspace wB -> idx=2 M" "$(
  LABELS_SNAPSHOT="$tmp/watched.json" LABELS_GLYPHS="$tmp/glyphs.json" ../watch.sh sweep \
    | grep '^workspace wB')"
echo 'not json' >"$tmp/glyphs.json"
check "a bad glyph table shows no glyphs" "workspace wA -> idx=1" "$(
  LABELS_SNAPSHOT="$tmp/watched.json" LABELS_GLYPHS="$tmp/glyphs.json" ../watch.sh sweep 2>&1 \
    | grep '^workspace wA')"

jq '.result.snapshot.workspaces = [
  {workspace_id: "wA", number: 1, worktree: {repo_key: "r", is_linked_worktree: false}},
  {workspace_id: "wB", number: 2},
  {workspace_id: "wC", number: 3, worktree: {repo_key: "r", is_linked_worktree: true}}]' \
  snapshot.json >"$tmp/tree.json"
# switch_to <slot> -> the workspace that switch.sh focuses
switch_to() {
  : >"$tmp/focus.log"
  env -u HERDR_BIN_PATH HERDR_MOCK_SNAPSHOT="$tmp/tree.json" HERDR_MOCK_LOG="$tmp/focus.log" \
    ../switch.sh "$1"
  sed -n 's/^workspace focus //p' "$tmp/focus.log"
}
check "switch skips a worktree under its checkout" "wB" "$(switch_to 2)"
check "switch to an empty slot focuses nothing" "" "$(switch_to 3)"

# alive_after <seconds> <env argument>...: "alive" if the watcher still runs after the time.
alive_after() {
  local seconds=$1 pid result=gone
  shift
  env "$@" ../watch.sh watch >/dev/null 2>&1 &
  pid=$!
  sleep "$seconds"
  kill -0 "$pid" 2>/dev/null && result=alive
  pkill -P "$pid" 2>/dev/null
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  echo "$result"
}
check "the watcher outlives a socket that it cannot reach" \
  alive "$(alive_after 3 HERDR_SOCKET_PATH="$tmp/none.sock")"
check "the watcher outlives a start with no socket path" \
  alive "$(alive_after 3 -u HERDR_SOCKET_PATH)"

# Fake lockf: logs its arguments, and if it leads its own process group. Starts nothing.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/lockf" <<EOF
#!/bin/sh
[ "\$(ps -o pgid= -p \$\$ | tr -d ' ')" = \$\$ ] && group=own || group=shared
echo "\$group \$*" >>"$tmp/lockf.log"
EOF
chmod +x "$tmp/bin/lockf"
# ensure_log <env argument>...: what `ensure` starts.
ensure_log() {
  : >"$tmp/lockf.log"
  env -u HERDR_SESSION PATH="$tmp/bin:$PATH" XDG_STATE_HOME="$tmp/xdg" "$@" ../watch.sh ensure
  for _ in $(seq 10); do [ -s "$tmp/lockf.log" ] || sleep 0.1; done
  cat "$tmp/lockf.log"
}
check "ensure starts a watcher that outlives the pane of its caller" \
  "own -s -k -t 0 $tmp/xdg/herdr-labels/watch.lock ../watch.sh watch" "$(ensure_log)"
check "ensure starts nothing in a named herdr session" "" "$(ensure_log HERDR_SESSION=other)"

exit $fail
