#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/git-stack-ranges.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

# Global config enables 1Password commit signing, which fails headless.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null HOME="$tmp/home"
export GIT_AUTHOR_NAME="Test Dev" GIT_AUTHOR_EMAIL=dev@example.com
export GIT_COMMITTER_NAME="Test Dev" GIT_COMMITTER_EMAIL=dev@example.com
mkdir -p "$HOME"

new_repo() {
  repo="$tmp/$1"
  mkdir -p "$repo" && git -C "$repo" init -q -b main
  printf '# R\n' >"$repo/README.md"
  git -C "$repo" add -A && git -C "$repo" commit -q -m Init
}
spice() { git-spice -C "$repo" "$@" --no-prompt >/dev/null 2>&1; }
stack() {
  local branch
  for branch in "$@"; do
    printf '%s\n' "$branch" >"$repo/$branch.txt"
    git -C "$repo" add -A
    spice branch create "$branch" -m "$branch"
  done
}
sha() { git -C "$repo" rev-parse "$1"; }
run() { (cd "$repo" && "$script" "$@") >"$tmp/out" 2>"$tmp/err"; }

mkdir -p "$tmp/plain"
(cd "$tmp/plain" && "$script") >/dev/null 2>"$tmp/err"; code=$?
check "not a repo: exit 1" 1 "$code"
check "not a repo: message" "git-stack-ranges: Not inside a git work tree." "$(cat "$tmp/err")"

new_repo untracked
run; code=$?
check "untracked: exit 1" 1 "$code"
check "untracked: message" \
  "git-stack-ranges: git-spice does not track this repo." "$(cat "$tmp/err")"
check "untracked: no git-spice data" "" "$(git -C "$repo" for-each-ref refs/spice/)"

new_repo three
spice repo init --trunk main
stack a b c
run; code=$?
check "3 branches: exit 0" 0 "$code"
check "3 branches: output" "parent: main
a $(sha main)..$(sha a)
b $(sha a)..$(sha b)
c $(sha b)..$(sha c)" "$(cat "$tmp/out")"

git -C "$repo" switch -q b
run; code=$?
check "not top: exit 1" 1 "$code"
check "not top: message" \
  "git-stack-ranges: b is not the top of its stack (above: c)." "$(cat "$tmp/err")"

stack d
git -C "$repo" switch -q c
run; code=$?
check "fork: exit 1" 1 "$code"
check "fork: message" \
  "git-stack-ranges: b has 2 branches above it. Review each top branch on its own." \
  "$(cat "$tmp/err")"

git -C "$repo" switch -q -c loose
run; code=$?
check "untracked branch: exit 1" 1 "$code"
check "untracked branch: message" \
  "git-stack-ranges: git-spice does not track loose." "$(cat "$tmp/err")"

new_repo remote
spice repo init --trunk main
git -C "$repo" update-ref refs/remotes/origin/main "$(sha main)"
stack a b
run
check "remote trunk: parent" "parent: origin/main" "$(head -n 1 "$tmp/out")"
check "remote trunk: bottom range" "a $(sha main)..$(sha a)" "$(sed -n 2p "$tmp/out")"

# The feature branch is tracked, because git-spice refuses an untracked base.
new_repo base
spice repo init --trunk main
stack x a b
run; code=$?
check "feature base: exit 0" 0 "$code"
check "feature base: output" "parent: main
x $(sha main)..$(sha x)
a $(sha x)..$(sha a)
b $(sha a)..$(sha b)" "$(cat "$tmp/out")"

run a; code=$?
check "bottom branch: exit 0" 0 "$code"
check "bottom branch: output" "parent: x
a $(sha x)..$(sha a)
b $(sha a)..$(sha b)" "$(cat "$tmp/out")"

run nope; code=$?
check "bottom not below: exit 1" 1 "$code"
check "bottom not below: message" "git-stack-ranges: nope is not below b." "$(cat "$tmp/err")"

new_repo two-stacks
spice repo init --trunk main
stack a
git -C "$repo" switch -q main
stack b
git -C "$repo" switch -q a
run; code=$?
check "two stacks on trunk: exit 0" 0 "$code"
check "two stacks on trunk: output" "parent: main
a $(sha main)..$(sha a)" "$(cat "$tmp/out")"

exit "$fail"
