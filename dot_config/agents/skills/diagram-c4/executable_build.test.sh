#!/usr/bin/env bash
# Usage: build.test.sh
# Tests build.sh with the example model of the skill. Needs `likec4`. No LLM.
# Exit codes: 0 all passed, 1 a failure.
set -uo pipefail

dir="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
failed=0
export XDG_STATE_HOME="$tmp/state"

check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected '$3', got '$2'"
    failed=1
  fi
}

page="$("$dir/build.sh" "$dir/example.c4" "$tmp/new folder/page.html")"
check "example builds" "$?" 0
check "prints the link of the page" "$page" "file://$tmp/new%20folder/page.html"
check "page selects the change" "$(grep -c '#/view/index/?diff=change' "$tmp/new folder/page.html")" 1
check "arrows have right angles" "$(grep -c 'id:`index`,routing:`ortho`' "$tmp/new folder/page.html")" 1
check "page has the light and dark colors" "$(grep -cE 'dracula-background: #(282a36|ffffff)' "$tmp/new folder/page.html")" 2

sed 's/checkout -\[depends\]-> legacy/checkout -[depends]-> missing/' "$dir/example.c4" >"$tmp/bad.c4"
error="$("$dir/build.sh" "$tmp/bad.c4" "$tmp/bad.html" 2>&1 >/dev/null)"
check "invalid model fails" "$?" 1
check "error has the reason" "$(grep -c "named 'missing'" <<<"$error")" 1
check "invalid model makes no page" "$([ -e "$tmp/bad.html" ] && echo page || echo none)" none

"$dir/build.sh" "$tmp/none.c4" "$tmp/none.html" 2>/dev/null
check "missing model is a usage error" "$?" 1

PATH=/usr/bin:/bin "$BASH" "$dir/build.sh" "$dir/example.c4" "$tmp/none.html" 2>/dev/null
check "missing likec4 has its own exit code" "$?" 4
check "failures are in the log" "$(grep -c 'LikeC4 failed' "$tmp/state/diagram-renderer/log")" 2

exit "$failed"
