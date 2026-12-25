#!/usr/bin/env bash
# Usage: git-squash-fixups.sh [--dry-run | --keep-conflict] <parent> [<repair>:<target>...]
#        git-squash-fixups.sh --continue <backup-ref>
# Squashes repair commits into the commits that they repair.
# <parent> is the parent ref/SHA: the `parent:` line of git-diff-context.sh.
# Each squash means: commit <repair> is a repair of commit <target>.
# <repair> must be NEWER than <target>. Both must lie strictly within <parent>..HEAD.
# With no squashes, the script only squashes the pending fixup!/amend! commits.
#
# Pipeline:
#   1. Validate: clean tree, no rebase in progress, no merge commits in range, every squash
#      in range and correctly ordered, no commit used as both repair and target.
#   2. Save a backup ref so the pre-rewrite branch is always recoverable.
#   3. `git rebase -i --autosquash --update-refs <parent>` with this script as GIT_SEQUENCE_EDITOR.
#      --autosquash places any pending fixup!/amend! commits. The editor pass then moves
#      each <repair> line to sit right after its <target> block and marks it `fixup`.
#   4. On any conflict or failure: `git rebase --abort`, reset back to the backup, exit 1.
#      The script never resolves a conflict itself. With --keep-conflict, a conflict leaves the
#      rebase in progress and exits 3. After the caller resolves and stages the files, --continue
#      goes on. At the end, the files must be the same as at the backup ref, else exit 1 with the
#      squash in place.
#   5. If git-spice tracks the branch and branches are stacked on it, restack them with
#      `git-spice upstack restack --skip-start`.
#
# Emits a keyed text block on stdout for the caller's summary: backup-ref, squashes-applied
# (one indented `<repair> -> <target>` line for each squash), commits-before, commits-after,
# upstack-restack, result. --dry-run prints dry-run, commits-before, and planned-squashes.
# Makes no other git writes (no push, no remote change, no commit outside the rebase and the
# restack). Exit codes: 0 ok, 1 failure, 3 conflict with the rebase in progress: stdout has
# backup-ref and one `conflict: <file>` line for each file. A failure of the first call before the
# restack leaves the branch at the backup ref. A failed restack keeps the squash, and its error has
# the backup ref.
set -euo pipefail

die() { printf 'git-squash-fixups: %s\n' "$1" >&2; exit 1; }
# shellcheck source=git-lib.sh
source "$(dirname "$0")/git-lib.sh"

# The parent process runs this script again as the rebase todo editor.
# $REVIEW_ME_SQUASHES holds one "<full-repair-sha> <full-target-sha>" pair per line.
if [ "${1:-}" = "--edit-todo" ]; then
  todo="$2"
  mapfile -t lines < "$todo"

  # Index of the todo line whose sha matches $1 (todo shas are abbreviated). -1 if absent.
  find_line() {
    local want="$1" i cmd sha
    for i in "${!lines[@]}"; do
      read -r cmd sha _ <<< "${lines[$i]}"
      case "$cmd" in pick|p|reword|r|edit|e|squash|s|fixup|f) ;; *) continue ;; esac
      [ -n "$sha" ] || continue
      case "$want" in "$sha"*) printf '%s\n' "$i"; return 0 ;; esac
    done
    printf '%s\n' "-1"
  }

  declare -A placed=()   # per target: how many repairs we already inserted after it
  while read -r src tgt; do
    [ -n "$src" ] || continue
    si="$(find_line "$src")"; ti="$(find_line "$tgt")"
    [ "$si" -ge 0 ] || die "Repair commit ${src:0:7} not in rebase todo."
    [ "$ti" -ge 0 ] || die "Target commit ${tgt:0:7} not in rebase todo."

    line="${lines[$si]}"
    read -r _ sha rest <<< "$line"
    unset 'lines[si]'; lines=("${lines[@]}")            # remove, then recompact
    [ "$si" -lt "$ti" ] && ti=$((ti - 1))               # target shifted left

    # Insert directly after the target, ahead of any fixup!/amend! lines --autosquash
    # already attached. Those were written against the current tip and must stay last.
    # Multiple repairs for one target keep their commit order.
    at=$((ti + 1 + ${placed[$tgt]:-0}))
    placed[$tgt]=$(( ${placed[$tgt]:-0} + 1 ))

    new=("${lines[@]:0:$at}" "fixup $sha $rest" "${lines[@]:$at}")
    lines=("${new[@]}")
  done <<< "${REVIEW_ME_SQUASHES:-}"

  printf '%s\n' "${lines[@]}" > "$todo"
  exit 0
fi

# Exits 3 if the rebase stopped at a conflict.
report_conflict() {
  local files
  files="$(git diff --no-ext-diff --name-only --diff-filter=U)"
  [ -n "$files" ] || return 0
  printf 'backup-ref: %s\n' "$1"
  while read -r file; do printf 'conflict: %s\n' "$file"; done <<< "$files"
  exit 3
}

# The branches above a git-spice branch stay on the old commits until a restack.
# Check refs/spice/data first: git-spice commands initialize git-spice in a repo that has none.
restack_upper() {
  restack=none
  git rev-parse --verify --quiet refs/spice/data >/dev/null && command -v git-spice >/dev/null || return 0
  local current ups
  current="$(git branch --show-current)"
  ups="$(git-spice log short --json --no-prompt 2>/dev/null \
    | jq -r --arg b "$current" 'select(.name == $b) | .ups // [] | length')"
  [ "${ups:-0}" -gt 0 ] || return 0
  git-spice upstack restack --skip-start --no-prompt >/dev/null 2>&1 \
    || die "Squash done, but the restack of the upper branches failed. Backup: $1. Run: git-spice upstack restack --skip-start"
  restack="done"
}

if [ "${1:-}" = "--continue" ]; then
  backup="${2:-}"
  case "$backup" in refs/git-squash-fixups/*) ;; *) die "--continue needs the backup ref." ;; esac
  git rev-parse --verify --quiet "$backup" >/dev/null || die "Backup ref '$backup' not found."
  [ -e "$(git rev-parse --git-path rebase-merge)" ] || die "No rebase in progress."
  report_conflict "$backup"
  if ! GIT_EDITOR=true git rebase --continue >/dev/null 2>&1; then
    report_conflict "$backup"
    die "The rebase does not continue. See git status. Backup: $backup"
  fi
  git diff --no-ext-diff --quiet "$backup" HEAD \
    || die "Squash done, but the files are not the same as before it. Backup: $backup"
  restack_upper "$backup"
  printf 'backup-ref: %s\nupstack-restack: %s\nresult: ok\n' "$backup" "$restack"
  exit 0
fi

dry_run=no
keep_conflict=no
case "${1:-}" in
  --dry-run) dry_run=yes; shift ;;
  --keep-conflict) keep_conflict=yes; shift ;;
esac

[ "$#" -ge 1 ] \
  || die "Usage: git-squash-fixups.sh [--dry-run | --keep-conflict] <parent> [<repair>:<target>...]"
parent="$1"; shift

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git work tree."
git rev-parse --verify --quiet "$parent" >/dev/null || die "Parent ref '$parent' not found."
[ -z "$(git status --porcelain)" ] || die "Working tree not clean. Commit or stash first."
for d in rebase-merge rebase-apply; do
  [ -e "$(git rev-parse --git-path "$d")" ] && die "A rebase is already in progress."
done

parent_sha="$(git rev-parse "$parent")"
head_sha="$(git rev-parse HEAD)"
[ "$parent_sha" != "$head_sha" ] || die "HEAD == parent; no branch commits to rewrite."
[ -z "$(git rev-list --merges "$parent_sha"..HEAD)" ] \
  || die "Range contains merge commits; refusing to flatten history."

# Validate all squashes before the first write.
squashes=""; repairs=""; targets=""
for squash in "$@"; do
  case "$squash" in *:*) ;; *) die "Bad squash '$squash'; expected <repair>:<target>." ;; esac
  src="$(git rev-parse --verify --quiet "${squash%%:*}^{commit}")" \
    || die "Repair commit '${squash%%:*}' not found."
  tgt="$(git rev-parse --verify --quiet "${squash##*:}^{commit}")" \
    || die "Target commit '${squash##*:}' not found."
  [ "$src" != "$tgt" ] || die "Squash '$squash' folds a commit into itself."
  in_range "$parent_sha" "$src" || die "Repair ${src:0:7} is outside $parent..HEAD."
  in_range "$parent_sha" "$tgt" || die "Target ${tgt:0:7} is outside $parent..HEAD."
  git merge-base --is-ancestor "$tgt" "$src" \
    || die "Target ${tgt:0:7} is not an ancestor of repair ${src:0:7}; use <newer>:<older>."
  case "$repairs" in *"$src"*) die "Commit ${src:0:7} given as repair twice." ;; esac
  case "$targets" in *"$src"*) die "Commit ${src:0:7} is both a repair and a target." ;; esac
  case "$repairs" in *"$tgt"*) die "Commit ${tgt:0:7} is both a repair and a target." ;; esac
  repairs="$repairs $src"; targets="$targets $tgt"
  squashes="$squashes$src $tgt
"
done

# Repairs for one target build on each other, so they must apply in commit order.
squashes="$(git rev-list --reverse "$parent_sha"..HEAD | while read -r sha; do
  grep "^$sha " <<< "$squashes" || true
done)"

before="$(git rev-list --count "$parent_sha"..HEAD)"

if [ "$dry_run" = yes ]; then
  printf 'dry-run: yes\ncommits-before: %d\nplanned-squashes: %d\n' "$before" "$#"
  while read -r src tgt; do
    [ -n "$src" ] || continue
    printf '  %s %s -> %s %s\n' \
      "$(git rev-parse --short "$src")" "$(git log -1 --format=%s "$src")" \
      "$(git rev-parse --short "$tgt")" "$(git log -1 --format=%s "$tgt")"
  done <<< "$squashes"
  exit 0
fi

backup="refs/git-squash-fixups/backup-$(date +%Y%m%d-%H%M%S)"
git update-ref "$backup" "$head_sha"

self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
if ! REVIEW_ME_SQUASHES="$squashes" \
     GIT_SEQUENCE_EDITOR="'$self' --edit-todo" \
     GIT_EDITOR=true \
     git rebase -i --autosquash --update-refs "$parent_sha" >/dev/null 2>&1; then
  [ "$keep_conflict" = no ] || report_conflict "$backup"
  git rebase --abort >/dev/null 2>&1 || true
  git reset --hard "$head_sha" >/dev/null 2>&1 || true
  die "Rebase failed (conflict or bad todo). Branch restored to $head_sha. Backup: $backup"
fi

after="$(git rev-list --count "$parent_sha"..HEAD)"

restack_upper "$backup"
printf 'backup-ref: %s\n' "$backup"
printf 'squashes-applied: %d\n' "$#"
while read -r src tgt; do
  [ -n "$src" ] || continue
  printf '  %s -> %s\n' "${src:0:7}" "${tgt:0:7}"
done <<< "$squashes"
printf 'commits-before: %d\ncommits-after: %d\n' "$before" "$after"
printf 'upstack-restack: %s\nresult: ok\n' "$restack"
