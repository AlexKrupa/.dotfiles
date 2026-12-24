#!/usr/bin/env bash
# Checks progress.sh with scratch plan files.
set -u

script="$(cd "$(dirname "$0")" && pwd)/progress.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

cat >"$tmp/plan.md" <<'PLAN'
# Plan

### Task 1: First

**Blocked by:** None
**Status:** done

### Task 2: Second

**Blocked by:** 1
**Status:** todo

### Task 3: Third

**Blocked by:** 1
**Status:** todo
PLAN
check "counts done and total tasks" "1 3" "$("$script" "$tmp/plan.md")"

sed 's/^\*\*Status:\*\* done$/**Status:** todo/' "$tmp/plan.md" >"$tmp/todo.md"
check "counts no task done" "0 3" "$("$script" "$tmp/todo.md")"

sed 's/^\*\*Status:\*\* todo$/**Status:** done/' "$tmp/plan.md" >"$tmp/done.md"
check "counts all tasks done" "3 3" "$("$script" "$tmp/done.md")"

echo '# Plan with no task' >"$tmp/empty.md"
check "plan with no task prints nothing" "" "$("$script" "$tmp/empty.md")"

"$script" "$tmp/missing.md" 2>/dev/null; code=$?
check "missing plan exits 1" 1 "$code"

exit $fail
