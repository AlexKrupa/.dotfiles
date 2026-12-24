#!/usr/bin/env bash
# Checks progress.sh with a scratch git repo and fake Superpowers workspaces.
set -u

script="$(cd "$(dirname "$0")" && pwd)/progress.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

repo="$tmp/repo"
workspace="$repo/.superpowers/sdd/foo"
mkdir -p "$repo/docs" "$workspace"
git -C "$repo" init -q
plan="$repo/docs/foo.md"
printf '# Foo\n\n### Task 1: a\n\n### Task 2: b\n\n### Task 3: c\n' >"$plan"
cd "$repo" || exit 1

out=$("$script" "$plan"); code=$?
check "no workspace: exit 0" 0 "$code"
check "no workspace: no output" "" "$out"

echo 'docs/foo.md' >"$workspace/plan-path"
check "no ledger: no output" "" "$("$script" "$plan")"

cat >"$workspace/progress.md" <<'EOT'
# SDD ledger - plan: docs/foo.md
Setup: Ruling: no worktree
EOT
check "free-text lines only: 0 of 3" "0 3" "$("$script" "$plan")"

cat >"$workspace/progress.md" <<'EOT'
# SDD ledger - plan: docs/foo.md
Task 1: complete (commits a..b, tests: make test -> pass)
Task 1: minor (deferred): name is long
Task 2: parked - retry loop
EOT
check "one task complete: 1 of 3" "1 3" "$("$script" "$plan")"

cat >>"$workspace/progress.md" <<'EOT'
Task 2: complete (commits c..d, tests: make test -> pass)
Task 3: complete (commits e..f, tests: make test -> pass)
EOT
check "all tasks complete: 3 of 3" "3 3" "$("$script" "$plan")"

cd "$tmp" || exit 1
out=$("$script" "$plan" 2>"$tmp/err"); code=$?
check "outside a repo: exit 0" 0 "$code"
check "outside a repo: no output" "" "$out"
check "outside a repo: no error" "" "$(cat "$tmp/err")"

exit $fail
