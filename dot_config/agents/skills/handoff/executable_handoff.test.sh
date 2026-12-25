#!/usr/bin/env bash
# Checks handoff.sh with a real git repo, fake herdr, and a fake `kamaji submit-after-turn`.
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/handoff.sh"
tmp=$(cd "$(mktemp -d)" && pwd -P) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

mkdir -p "$tmp/bin" "$tmp/home"
cat >"$tmp/bin/herdr" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "pane current") echo '{"result":{"pane":{"pane_id":"wL:p1"}}}' ;;
esac
EOF
# Fake kamaji: `submit-after-turn` logs its arguments and the prompt on stdin. The real program runs
# the other commands.
KAMAJI_REAL=$(command -v kamaji)
export KAMAJI_REAL
cat >"$tmp/bin/kamaji" <<'EOF'
#!/bin/sh
[ "$1" = submit-after-turn ] || exec "$KAMAJI_REAL" "$@"
if [ -n "${MOCK_FAIL:-}" ]; then echo "kamaji: no agent in pane wL:p1" >&2; exit 1; fi
{ printf 'args %s\n' "$*"; printf 'prompt '; cat; } >"$MOCK_LOG"
EOF
chmod +x "$tmp/bin/herdr" "$tmp/bin/kamaji"

git init -q "$tmp/my-repo"
unset REX_SESSION
export PATH="$tmp/bin:$PATH" HOME="$tmp/home" MOCK_LOG="$tmp/log" HERDR_ENV=1
export HANDOFF_DATE=2026-10-18-1430
cd "$tmp/my-repo" || exit 1

out=$("$script" path 'Retry logic!' ABC-123)
check "path: ticket and slug" \
  "$tmp/home/.ai/my-repo/handoffs/2026-10-18-1430-ABC-123-retry-logic.md" "$out"
check "path: folder exists" yes "$([ -d "$tmp/home/.ai/my-repo/handoffs" ] && echo yes)"

out=$("$script" path 'retry logic')
check "path: no ticket" "$tmp/home/.ai/my-repo/handoffs/2026-10-18-1430-retry-logic.md" "$out"

"$script" path '!!' >/dev/null 2>&1
check "path: topic with no letters fails" 1 "$?"

file="$tmp/home/.ai/my-repo/handoffs/2026-10-18-1430-retry-logic.md"
"$script" refresh "$file" >/dev/null 2>&1
check "refresh: missing file fails" 1 "$?"

echo handoff >"$file"
out=$(env -u HERDR_ENV -u REX_SESSION "$script" refresh "$file" 2>&1)
check "refresh prints the prompt and exits 4 outside a multiplexer: exit 4" 4 "$?"
check "refresh prints the prompt and exits 4 outside a multiplexer: prompt" "Continue from \`$file\`." "$out"

"$script" refresh "$file" >/dev/null
check "refresh: pane and title" "args submit-after-turn wL:p1 --clear 2026-10-18-1430-retry-logic" \
  "$(sed -n 1p "$MOCK_LOG")"
check "refresh: prompt" "prompt Continue from \`$file\`." "$(sed -n 2p "$MOCK_LOG")"

out=$(MOCK_FAIL=1 "$script" refresh "$file" 2>&1)
check "refresh: the error of kamaji: exit 1" 1 "$?"
check "refresh: the error of kamaji: text" "kamaji: no agent in pane wL:p1" "$out"

exit $fail
