#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/git-stack-sync.sh"
tmp=$(cd "$(mktemp -d)" && pwd -P) || exit 1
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
mkdir -p "$HOME" "$tmp/bin"

# With no forge, `repo sync` finds no merged PR and `stack submit` fails. This git-spice runs
# `$tmp/sync` in place of the sync, and records the submits. All other commands are real.
real="$(command -v git-spice)"
cat >"$tmp/bin/git-spice" <<END
#!/usr/bin/env bash
case "\$1 \$2" in
  "repo sync") . "$tmp/sync" ;;
  "stack submit") echo "\$(git branch --show-current): \$*" >>"$tmp/submits"; . "$tmp/submit" ;;
  *) exec "$real" "\$@" ;;
esac
END
chmod +x "$tmp/bin/git-spice"
export PATH="$tmp/bin:$PATH"

spice() { git-spice -C "$repo" "$@" --no-prompt >/dev/null 2>&1; }
stack() {
  local branch
  for branch in "$@"; do
    printf '%s\n' "$branch" >"$repo/$branch.txt"
    git -C "$repo" add -A
    spice branch create "$branch" -m "$branch"
  done
}
# Branches 1-2-3-4-5, and 3a on top of 3. Branch 5 is checked out.
new_fork() {
  repo="$tmp/$1"
  : >"$tmp/submits"
  echo true >"$tmp/sync"
  echo true >"$tmp/submit"
  mkdir -p "$repo" && git -C "$repo" init -q -b main
  git -C "$repo" commit -q --allow-empty -m Init
  spice repo init --trunk main
  stack 1 2 3 4 5
  git -C "$repo" switch -q 3
  stack 3a
  git -C "$repo" switch -q 5
}
commit_on() {
  git -C "$repo" switch -q "$1"
  printf '%s\n' "$3" >"$repo/$2"
  git -C "$repo" add -A && git -C "$repo" commit -q -m "$2 on $1"
}
run() { (cd "$repo" && "$script" "$@") >"$tmp/out" 2>"$tmp/err"; }
current() { git -C "$repo" branch --show-current; }
heads() { git -C "$repo" for-each-ref --format='%(refname) %(objectname)' refs/heads; }
# Prints the branches that are not on top of the branch before them in the pair.
not_restacked() {
  local pair
  for pair in "$@"; do
    git -C "$repo" merge-base --is-ancestor "${pair%:*}" "${pair#*:}" || printf '%s ' "$pair"
  done
}
fork_pairs=(1:2 2:3 3:3a 3:4 4:5)

mkdir -p "$tmp/plain"
(cd "$tmp/plain" && "$script" restack) >/dev/null 2>"$tmp/err"; code=$?
check "not a repo: exit 1" 1 "$code"
check "not a repo: message" "git-stack-sync: Not inside a git work tree." "$(cat "$tmp/err")"

new_fork from-5
commit_on 3 new.txt new
git -C "$repo" switch -q 5
check "from 5: the test needs a restack" "3:3a 3:4 " "$(not_restacked "${fork_pairs[@]}")"
run nope; code=$?
check "unknown command: exit 1" 1 "$code"
run restack; code=$?
check "from 5: exit 0" 0 "$code"
check "from 5: all branches restacked" "" "$(not_restacked "${fork_pairs[@]}")"
check "from 5: 5 is checked out" 5 "$(current)"

commit_on 1 new1.txt new
git -C "$repo" switch -q --detach
run restack; code=$?
check "detached: exit 0" 0 "$code"
check "detached: all branches restacked" "" "$(not_restacked "${fork_pairs[@]}")"
check "detached: the lowest branch is checked out" 1 "$(current)"

git -C "$repo" switch -q 5
run submit; code=$?
check "submit: exit 0" 0 "$code"
check "submit: from the lowest branch" "1: stack submit --update-only --no-prompt" "$(cat "$tmp/submits")"
check "submit: 5 is checked out" 5 "$(current)"

echo false >"$tmp/submit"
run submit; code=$?
check "failed submit: exit 1" 1 "$code"
check "failed submit: 5 is checked out" 5 "$(current)"

echo false >"$tmp/sync"
commit_on 3 new3.txt new
run restack; code=$?
check "failed sync: exit 0" 0 "$code"
check "failed sync: all branches restacked" "" "$(not_restacked "${fork_pairs[@]}")"
check "failed sync: warning" 1 "$(grep -c 'warning: repo sync failed' "$tmp/err")"

git -C "$repo" switch -q main
stack other
before="$(heads)"
git -C "$repo" switch -q --detach
run restack; code=$?
check "several stacks: exit 1" 1 "$code"
check "several stacks: list" "1 2 3 3a 4 5
other" "$(tail -n 2 "$tmp/err")"
check "several stacks: no change" "$before" "$(heads)"
git -C "$repo" switch -q 5
run restack; code=$?
check "several stacks, from 5: exit 0" 0 "$code"

git -C "$repo" switch -q --no-track -c loose
run restack; code=$?
check "untracked branch: exit 1" 1 "$code"
check "untracked branch: message" "git-stack-sync: git-spice does not track loose." "$(cat "$tmp/err")"

new_fork merged
git -C "$repo" switch -q main
stack other
git -C "$repo" switch -q 5
# The merge of 1 to 5: the trunk gets their commits, and the sync deletes them.
cat >"$tmp/sync" <<END
git switch -q --detach
git update-ref refs/heads/main 5
for branch in 5 4 3 2 1; do "$real" branch delete --force "\$branch" --no-prompt; done
git switch -q --detach
END
run restack; code=$?
check "first branch deleted: exit 0" 0 "$code"
check "first branch deleted: branches" "3a main other" \
  "$(git -C "$repo" for-each-ref --format='%(refname:short)' refs/heads | paste -sd ' ' -)"
check "first branch deleted: 3a restacked" "" "$(not_restacked main:3a)"
check "first branch deleted: 3a is checked out" 3a "$(current)"

new_fork worktree
commit_on 3 new.txt new
git -C "$repo" switch -q 5
git -C "$repo" worktree add -q "$tmp/other" 3a
before="$(heads)"
for command in restack submit; do
  run "$command"; code=$?
  check "other worktree, $command: exit 2" 2 "$code"
  check "other worktree, $command: branch and path" "3a $tmp/other" "$(cat "$tmp/out")"
  check "other worktree, $command: no change" "$before" "$(heads)"
  check "other worktree, $command: 5 is checked out" 5 "$(current)"
done
check "other worktree: no submit" "" "$(cat "$tmp/submits")"

new_fork conflict
commit_on 3 3a.txt conflict
git -C "$repo" switch -q 5
run restack; code=$?
check "conflict: exit 3" 3 "$code"
check "conflict: the rebase is open" yes "$([ -d "$repo/.git/rebase-merge" ] && echo yes)"
check "conflict: branch for later" "git-stack-sync: restack conflict. After the rebase, check out 5." \
  "$(tail -n 1 "$tmp/err")"
run submit; code=$?
check "open rebase: exit 1" 1 "$code"
check "open rebase: message" "git-stack-sync: A rebase is in progress." "$(cat "$tmp/err")"

new_fork dirty
commit_on 2 5.txt conflict
git -C "$repo" switch -q 5
printf 'edit\n' >"$repo/5.txt"
echo 'touch "'"$tmp"'/synced"' >"$tmp/sync"
before="$(heads)"
run restack; code=$?
check "uncommitted changes: exit 1" 1 "$code"
check "uncommitted changes: files" "git-stack-sync: Uncommitted changes. Commit or stash them first:
 M 5.txt" "$(cat "$tmp/err")"
check "uncommitted changes: no sync" no "$([ -e "$tmp/synced" ] && echo yes || echo no)"
check "uncommitted changes: no change" "$before" "$(heads)"
check "uncommitted changes: 5 is checked out" 5 "$(current)"

new_fork untracked
commit_on 3 new.txt new
git -C "$repo" switch -q 5
printf 'x\n' >"$repo/untracked.txt"
run restack; code=$?
check "untracked file: exit 0" 0 "$code"
check "untracked file: all branches restacked" "" "$(not_restacked "${fork_pairs[@]}")"

exit "$fail"
