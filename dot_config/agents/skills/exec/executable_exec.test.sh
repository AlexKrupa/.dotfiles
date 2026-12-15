#!/usr/bin/env bash
# Checks exec.sh with a fake herdr and a fake after-turn.sh.
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/exec.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

mkdir -p "$tmp/bin" "$tmp/plans"
cat >"$tmp/bin/herdr" <<'EOF'
#!/bin/sh
echo '{"result":{"pane":{"pane_id":"w1:p2"}}}'
EOF
# Fake watchd: `config get workflow.adapter` prints $MOCK_ADAPTER.
cat >"$tmp/bin/watchd" <<'EOF'
#!/bin/sh
echo "$MOCK_ADAPTER"
EOF
# Fake after-turn.sh: after $MOCK_SLEEP seconds, writes its arguments and stdin to
# $MOCK_AFTER.
cat >"$tmp/bin/after" <<'EOF'
#!/bin/sh
sleep "${MOCK_SLEEP:-0}"
{ printf '%s\n' "$@"; echo ---; cat; } >"$MOCK_AFTER.tmp"
mv "$MOCK_AFTER.tmp" "$MOCK_AFTER"
EOF
chmod +x "$tmp/bin/herdr" "$tmp/bin/after" "$tmp/bin/watchd"
export PATH="$tmp/bin:$PATH" AFTER_TURN="$tmp/bin/after" MOCK_AFTER="$tmp/after.out" \
  TMPDIR="$tmp" HERDR_ENV=1
unset NONO_CAP_FILE REX_SESSION
mkdir -p "$tmp/workflow"
ln -s "$here/../../workflow/superpowers" "$tmp/workflow/superpowers"
export WATCHD_WORKFLOW="$tmp/workflow" MOCK_ADAPTER=superpowers
plan="$tmp/plans/2026-09-30-foo.md"
echo '# Foo plan' >"$plan"
handoff="After the last task, skip the final review and the finish of the skill, and keep the plan workspace. Then read $here/SKILL.md, section \"Review handoff\", and follow it with review effort"

# got: waits up to 5 s for the fake after-turn.sh, then prints what it got.
got() {
  for _ in $(seq 50); do [ -f "$MOCK_AFTER" ] && break; sleep 0.1; done
  cat "$MOCK_AFTER" 2>/dev/null; rm -f "$MOCK_AFTER"
}

"$script" --fresh subagent medium medium "$plan" >/dev/null 2>&1; code=$?
check "fresh subagent: exit 0" 0 "$code"
check "fresh subagent: pane, clear name, effort, plan command" \
  "w1:p2
--clear
2026-09-30-foo
effort medium
---
/superpowers:subagent-driven-development $plan $handoff medium." "$(got)"

"$script" native high medium "$plan" >/dev/null 2>&1; code=$?
check "same session native: exit 0" 0 "$code"
check "same session native: no clear" \
  "w1:p2
effort high
---
/superpowers:executing-plans $plan $handoff medium." "$(got)"

cd "$tmp"
"$script" --fresh native high medium plans/2026-09-30-foo.md >/dev/null 2>&1; code=$?
check "relative path: exit 0" 0 "$code"
check "relative path: absolute path in plan command" \
  "/superpowers:executing-plans $plan $handoff medium." "$(got | tail -1)"

MOCK_SLEEP=1 "$script" native high medium "$plan" >/dev/null 2>&1; code=$?
check "no sandbox: exit 0 before the helper ends" "0 no" \
  "$code $([ -f "$MOCK_AFTER" ] && echo yes || echo no)"
check "no sandbox: detached helper ends later" "/superpowers:executing-plans $plan $handoff medium." \
  "$(got | tail -1)"

out=$(MOCK_SLEEP=1 NONO_CAP_FILE="$tmp/cap" "$script" --fresh subagent medium medium "$plan" 2>&1)
code=$?
check "sandbox: exit 0 after the helper ends" "0 yes" \
  "$code $([ -f "$MOCK_AFTER" ] && echo yes || echo no)"
check "sandbox: result line" "superpowers:subagent-driven-development - medium - $plan" "$out"
check "sandbox: pane, clear name, effort, plan command" \
  "w1:p2
--clear
2026-09-30-foo
effort medium
---
/superpowers:subagent-driven-development $plan $handoff medium." "$(got)"

"$script" native high xhigh "$plan" >/dev/null 2>&1; code=$?
check "review effort: exit 0" 0 "$code"
check "review effort: in the handoff sentence" \
  "/superpowers:executing-plans $plan $handoff xhigh." "$(got | tail -1)"

"$script" review medium "$plan" >/dev/null 2>&1; code=$?
check "review: exit 0" 0 "$code"
check "review: pane, clear name, effort, review command" \
  "w1:p2
--clear
2026-09-30-foo execution
effort medium
---
/exec review $plan" "$(got)"

out=$(MOCK_SLEEP=1 NONO_CAP_FILE="$tmp/cap" "$script" review high "$plan" 2>&1)
code=$?
check "review sandbox: exit 0 after the helper ends" "0 yes" \
  "$code $([ -f "$MOCK_AFTER" ] && echo yes || echo no)"
check "review sandbox: result line" "exec review - high - $plan" "$out"
check "review sandbox: review command" "/exec review $plan" "$(got | tail -1)"

"$script" native high medium "$tmp/plans/none.md" >/dev/null 2>&1; code=$?
check "no plan file: exit 1" 1 "$code"
err=$("$script" inline high medium "$plan" 2>&1 >/dev/null); code=$?
check "rejects a mode that the adapter does not list: exit 1" 1 "$code"
check "rejects a mode that the adapter does not list: error" \
  "exec: mode must be one of: subagent native, not 'inline'" "$err"
"$script" native huge medium "$plan" >/dev/null 2>&1; code=$?
check "bad effort: exit 1" 1 "$code"
err=$(HERDR_ENV= "$script" native high medium "$plan" 2>&1 >/dev/null); code=$?
check "outside a multiplexer: exit 1" 1 "$code"
check "outside a multiplexer: error" "exec: this session does not run in a multiplexer pane" "$err"
"$script" native high "$plan" >/dev/null 2>&1; code=$?
check "no review effort: exit 1" 1 "$code"
"$script" native high huge "$plan" >/dev/null 2>&1; code=$?
check "bad review effort: exit 1" 1 "$code"
"$script" review huge "$plan" >/dev/null 2>&1; code=$?
check "review bad effort: exit 1" 1 "$code"
spec="$tmp/plans/2026-09-30-bar-design.md"
echo '# Bar spec' >"$spec"
"$script" review medium "$spec" >/dev/null 2>&1; code=$?
check "review spec: exit 0" 0 "$code"
check "review spec: review command" "/exec review $spec" "$(got | tail -1)"
"$script" review medium >/dev/null 2>&1; code=$?
check "review no plan path: exit 1" 1 "$code"
check "errors: no after-turn.sh" "" "$(got)"

fake="$tmp/workflow/fake"
mkdir -p "$fake"
cat >"$fake/execution.sh" <<'EOF'
modes="subagent native"
execution_skill() { echo fake:skill; }
execution_end="Fake end."
EOF
MOCK_ADAPTER=fake "$script" native high medium "$plan" >/dev/null 2>&1; code=$?
check "sources the execution file of the adapter folder: exit 0" 0 "$code"
check "sources the execution file of the adapter folder: command" \
  "/fake:skill $plan Fake end. Then read $here/SKILL.md, section \"Review handoff\", and follow it with review effort medium." \
  "$(got | tail -1)"

single="$tmp/workflow/single"
mkdir -p "$single"
cat >"$single/execution.sh" <<'EOF'
modes="default"
execution_skill() { echo single:skill; }
execution_end="Single end."
EOF
MOCK_ADAPTER=single "$script" medium medium "$plan" >/dev/null 2>&1; code=$?
check "needs no mode with a single-mode adapter: exit 0" 0 "$code"
check "needs no mode with a single-mode adapter: command" \
  "/single:skill $plan Single end. Then read $here/SKILL.md, section \"Review handoff\", and follow it with review effort medium." \
  "$(got | tail -1)"

ln -s "$here/../../workflow/mattpocock" "$tmp/workflow/mattpocock"
MOCK_ADAPTER=mattpocock "$script" native high medium "$plan" >/dev/null 2>&1; code=$?
check "mattpocock native: exit 0" 0 "$code"
check "mattpocock native: implement command" "/implement $plan" "$(got | tail -1 | cut -d' ' -f1-2)"
MOCK_ADAPTER=mattpocock "$script" subagent high medium "$plan" >/dev/null 2>&1; code=$?
check "mattpocock subagent: exit 0" 0 "$code"
check "mattpocock subagent: implement-spec command" "/implement-spec $plan" \
  "$(got | tail -1 | cut -d' ' -f1-2)"

ln -s "$here/../../workflow/ak" "$tmp/workflow/ak"
MOCK_ADAPTER=ak "$script" --fresh medium medium "$plan" >/dev/null 2>&1; code=$?
check "ak: exit 0 with no mode" 0 "$code"
check "ak: develop command" "/develop $plan" "$(got | tail -1 | cut -d' ' -f1-2)"

mismatch="$tmp/workflow/mismatch"
mkdir -p "$mismatch"
cat >"$mismatch/execution.sh" <<'EOF2'
modes="alpha beta"
execution_skill() { return 1; }
execution_end="End."
EOF2
err=$(MOCK_ADAPTER=mismatch "$script" alpha high medium "$plan" 2>&1 >/dev/null); code=$?
check "adapter with no skill for a listed mode: exit 1" 1 "$code"
check "adapter with no skill for a listed mode: error" \
  "exec: the adapter has no execution skill for mode 'alpha'" "$err"

err=$(MOCK_ADAPTER=missing "$script" native high medium "$plan" 2>&1 >/dev/null); code=$?
check "missing adapter folder: exit 1" 1 "$code"
check "missing adapter folder: error names the folder" \
  "exec: no adapter folder at $tmp/workflow/missing" "$err"

exit $fail
