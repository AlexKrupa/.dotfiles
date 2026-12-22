#!/usr/bin/env bash

# Formats the Markdown files that the agent edited with Prettier.
#   record  (PostToolUse on Edit|Write): adds the edited `.md` path to a list for the session.
#   flush   (Stop): formats the listed files with Prettier.
#   commit  (PreToolUse on Bash): runs `flush` before a commit, so the commit gets the wrapped text.
# The format runs once for each turn, not after each edit: a reflow makes the next `Edit` miss its
# `old_string`.
# A Prettier config in the repo wins over the personal config in `~/.config/prettier/config.json`.

set -euo pipefail

input=$(cat)
list="${TMPDIR:-/tmp}/claude-md-format/$(jq -r '.session_id' <<<"$input")"

record() {
  local path
  path=$(jq -r '.tool_input.file_path // ""' <<<"$input")
  [[ $path == *.md ]] || return 0
  mkdir -p "${list%/*}"
  echo "$path" >>"$list"
}

flush() {
  [[ -f $list ]] || return 0
  local path
  sort -u "$list" | while IFS= read -r path; do
    [[ -f $path ]] && format "$path"
  done
  rm -f "$list"
}

# Stages the reflow only when the file had no unstaged changes, so a partly staged file stays as
# the user staged it.
format() {
  local path=$1 directory=${1%/*} restage=false
  if git -C "$directory" diff --quiet -- "$path" 2>/dev/null \
    && ! git -C "$directory" diff --cached --quiet -- "$path" 2>/dev/null; then
    restage=true
  fi
  local frontmatter
  frontmatter=$(awk 'NR == 1 && $0 != "---" { exit } { print } NR > 1 && $0 == "---" { exit }' \
    "$path")
  local config=()
  if ! prettier --find-config-path "$path" >/dev/null 2>&1; then
    config=(--config "$HOME/.config/prettier/config.json")
  fi
  (cd "$directory" && prettier --write --log-level silent "${config[@]}" "$path") || return 0
  # Prettier splits long YAML values over several lines, and some skill loaders read only one line.
  if [[ -n $frontmatter ]]; then
    local body
    body=$(awk 'found { print; next } NR > 1 && $0 == "---" { found = 1 }' "$path")
    printf '%s\n%s\n' "$frontmatter" "$body" >"$path"
  fi
  if $restage; then
    git -C "$directory" add -- "$path"
  fi
}

case ${1:-} in
  record) record ;;
  flush) flush ;;
  commit)
    command=$(jq -r '.tool_input.command // ""' <<<"$input")
    if [[ $command =~ git[^\;\&\|]*\ commit|git-spice|chezmoi\ (re-)?add ]]; then
      flush
    fi
    ;;
  *)
    echo "md-format.sh: unknown mode '${1:-}', expected record, flush, or commit" >&2
    exit 1
    ;;
esac
