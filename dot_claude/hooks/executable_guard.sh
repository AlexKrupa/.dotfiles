#!/usr/bin/env bash

set -euo pipefail

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")

deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}
ask_reason=''

if printf '%s' "$cmd" | grep -Eq '(curl|wget)[^|]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z)?sh([[:space:]]|$)'; then
  deny "Blocked: piping a remote download into a shell. Download, inspect, then run."
fi

# Put each command on its own line.
segments=$(printf '%s' "$cmd" | tr ';&|' '\n')
b='[^[:alnum:]_-]'

if grep -E "(^|$b)(gh|glab)$b" <<<"$segments" | grep -E "${b}auth$b" | grep -E "${b}status($b|$)" \
  | grep -Eq "$b(--show-token|-t)($b|$)"; then
  deny "Blocked: printing the auth token. Use \`auth status\` without \`-t\`."
fi

if grep -E "(^|$b)gh$b" <<<"$segments" | grep -Eq "${b}auth${b}+token($b|$)"; then
  deny "Blocked: printing the GitHub token."
fi

if grep -E "(^|$b)git$b" <<<"$segments" | grep -Eq "${b}credential${b}+fill($b|$)"; then
  deny "Blocked: printing a git credential."
fi

readers='cat|head|tail|less|more|bat|grep|rg|awk|sed|cut|sort|strings|xxd|od|base64|cp|scp|source'
# `ssh -i` and `ssh-add` use the key without printing it.
if grep -E "(^|$b)($readers)$b|<" <<<"$segments" \
  | grep -Eq '\.ssh/id_[[:alnum:]_-]+([^[:alnum:]_.-]|$)'; then
  deny "Blocked: reading an SSH private key."
fi

secret_files='\.gradle/gradle\.properties|\.config/glab-cli/config\.yml|\.config/gh/hosts\.yml|\.netrc|\.aws/credentials|\.git-credentials|\.docker/config\.json|\.npmrc'
if grep -E "(^|$b)($readers)$b|<" <<<"$segments" \
  | grep -Eq "(~|\\\$HOME|\\\$\\{HOME\\}|$HOME)/($secret_files)([^[:alnum:]_.-]|$)"; then
  deny "Blocked: reading a credential file in the home directory."
fi

secret_names='token|secret|passw(or)?d|api_?key|credential'
if grep -Eq "^[[:space:]({]*(env|printenv|export[[:space:]]+-p|set|declare[[:space:]]+-[[:alpha:]]*x)[[:space:]]*$" <<<"$segments"; then
  deny "Blocked: printing all environment variables. Print one variable: \`printenv NAME\`."
fi
if grep -E "(^|$b)(echo|printf|printenv|declare|typeset)$b" <<<"$segments" \
  | grep -Eiq "(\\\$\\{?|printenv[[:space:]]+|-p[[:space:]]+)[[:alnum:]_]*($secret_names)"; then
  deny "Blocked: printing a secret environment variable."
fi

# gpg accepts shortened long options, e.g. `--export-secret-k`.
if grep -E "(^|$b)gpg2?$b" <<<"$segments" | grep -Eq "${b}--export-secret"; then
  deny "Blocked: exporting a GPG secret key."
fi

if grep -Eq '\.gnupg/private-keys-v1\.d' <<<"$segments"; then
  deny "Blocked: reading GPG private key files."
fi

# Templates have no secrets. The last word of `cp` is the target, not a read.
if grep -E "(^|$b)($readers)$b" <<<"$segments" \
  | sed -E 's/\.env\.(example|sample)//g; s/^([[:space:]({]*cp[[:space:]].*)[[:space:]][^[:space:]]+$/\1/' \
  | grep -Eq "(^|[[:space:]/'\"])\.env(\.[^[:space:]/'\"]+)?([[:space:]'\"]|$)"; then
  deny "Blocked: reading a \`.env\` file."
fi

git_lines=$(grep -E "(^|$b)git$b" <<<"$segments" || true)
# `git restore --staged` without `--worktree` only unstages.
restore_lines=$(grep -E "${b}restore$b" <<<"$git_lines" || true)
discard="${b}(checkout|switch)[[:space:]](.*[[:space:]])?(\.|--|-f|--force|--discard-changes)([[:space:]]|$)"
discard+="|${b}stash[[:space:]]+(drop|clear)($b|$)|${b}reset[[:space:]](.*[[:space:]])?--hard($b|$)"
if grep -Eq "$discard" <<<"$git_lines" \
  || grep -Ev "[[:space:]](--staged|-S)([[:space:]]|$)" <<<"$restore_lines" | grep -q . \
  || grep -Eq "[[:space:]](--worktree|-W)([[:space:]]|$)" <<<"$restore_lines"; then
  deny "Blocked: the command discards uncommitted changes. Commit or stash them first, or ask the user to run it."
fi

if grep -E "${b}push$b" <<<"$git_lines" \
  | grep -Eq "[[:space:]](-[[:alpha:]]*f[[:alpha:]]*|--force|\+[^[:space:]]+)([[:space:]]|$)"; then
  deny "Blocked: force push. Use \`--force-with-lease\` on your own branch, or ask the user."
fi

if grep -E "${b}branch$b" <<<"$git_lines" \
  | grep -Eq "[[:space:]]-[[:alpha:]]*D|[[:space:]](-d|--delete)[[:space:]].*(-f|--force)([[:space:]]|$)|[[:space:]](-f|--force)[[:space:]].*(-d|--delete)([[:space:]]|$)"; then
  deny "Blocked: force delete of a branch. Use \`git branch -d\`."
fi

if grep -E "(^|$b)git$b" <<<"$segments" | grep -E "${b}clean($b|$)" \
  | grep -Eq "[[:space:]](-[[:alpha:]]*f|--force)"; then
  deny "Blocked: \`git clean\` with \`-f\`. Remove the files with \`rm\`."
fi

if grep -E "(^|$b)xargs$b" <<<"$segments" | grep -Eq "$b(/bin/)?rm([[:space:]]|$)"; then
  deny "Blocked: rm through xargs. The hook cannot see the targets. Use rm with the paths."
fi

if grep -E "(^|$b)security$b" <<<"$segments" | grep -E "${b}find-(generic|internet)-password($b|$)" \
  | grep -Eq "$b-[[:alpha:]]*[wg]"; then
  deny "Blocked: printing a Keychain secret. Omit \`-w\` and \`-g\`."
fi

if grep -E "(^|$b)security$b" <<<"$segments" | grep -E "${b}dump-keychain($b|$)" \
  | grep -Eq "$b-[[:alpha:]]*d"; then
  deny "Blocked: printing all Keychain secrets. Omit \`-d\`."
fi

# rm: allow only targets inside the session start directory, the temp directories, and `~/.ai`.
# Return codes: 1 - outside, 2 - expansion, 3 - `cd` not resolved, 4 - no parent dir,
# 5 - session start directory not known.
inside() {
  local dir=$1 equal_ok=$2 root
  [[ -n $project && -n $equal_ok && $dir == "$project" ]] && return 0
  for root in ${project:+"$project"} "${roots[@]}"; do
    [[ $dir == "$root"/* ]] && return 0
  done
  [[ -n $project ]] && return 1
  return 5
}

resolve_dir() {
  cd "${1:-/}" 2>/dev/null && pwd -P
}

rm_target_ok() {
  local t=$1 equal_ok=$2 parent dir
  [[ $t == '~' || $t == '~/'* ]] && t=$HOME${t#\~}
  [[ $t == *['$`']* || $t == '~'* ]] && return 2
  if [[ $t != /* ]]; then
    [[ -n $base ]] || return 3
    t=$base/$t
  fi
  if [[ $t == *['*?[']* ]]; then
    dir=${t%%['*?[']*}
    dir=$(resolve_dir "${dir%/*}") || return 4
    inside "$dir" 1
    return
  fi
  if [[ $t == */ && -d $t ]]; then
    # A trailing slash makes rm follow a symlink.
    dir=$(resolve_dir "$t") || return 4
    inside "$dir" "$equal_ok"
    return
  fi
  while [[ $t == */ && $t != / ]]; do t=${t%/}; done
  case ${t##*/} in
    . | .. | '') dir=$(resolve_dir "$t") || return 4 ;;
    *)
      # Resolve only the parent: `rm` removes a symlink, not its target.
      parent=${t%/*}
      dir=$(resolve_dir "$parent")/${t##*/} || return 4
      ;;
  esac
  inside "$dir" "$equal_ok"
}

# A target that rm cannot resolve gets no decision: the permission mode decides.
# find gets a block, because the `Bash(find *)` allow rule skips the permission mode.
check_target() {
  local target=$1 label=$2 strict=${3:-} equal_ok=${4:-} rc=0
  rm_target_ok "$target" "$equal_ok" || rc=$?
  [[ $rc == 1 ]] && ask_reason+="$label on \`$target\`: the path is not inside $project, a temp directory, or ~/.ai. "
  [[ -n $strict ]] || return 0
  case $rc in
    2) deny "Blocked: $label on \`$target\`. Use a path without variables or command substitution." ;;
    3) deny "Blocked: $label on \`$target\`. The command also uses \`cd\`. Use an absolute path." ;;
    4) deny "Blocked: $label on \`$target\`. The parent directory does not exist." ;;
    5) deny "Blocked: $label on \`$target\`. The session start directory is not known." ;;
  esac
}

# `(` and `{` start a subshell or a group.
start='^[[:space:]({]*'
wrappers='((sudo|command|env|nohup|time|nice|exec|eval)[[:space:]]+|(ba|z)?sh[[:space:]]+-c[[:space:]]+)*'
rm_lines=$(grep -E "$start$wrappers"'["'"'"']?\\?(/usr)?(/bin/)?rm([[:space:]]|$)' \
  <<<"$segments" || true)
find_lines=$(grep -E "(^|$b)find[[:space:]]" <<<"$segments" \
  | grep -E "[[:space:]](-delete|-exec(dir)?[[:space:]]+(/bin/)?rm)([[:space:]]|$)" || true)
if grep -E "(^|$b)fd$b" <<<"$segments" \
  | grep -Eq "[[:space:]](-[xX]|--exec(-batch)?)[[:space:]]+(/bin/)?rm([[:space:]]|$)"; then
  deny "Blocked: rm through fd. The hook cannot see the targets. Use \`find -delete\` or rm with the paths."
fi
if [[ -n $rm_lines || -n $find_lines ]]; then
  project=$(resolve_dir "${CLAUDE_PROJECT_DIR:-/nonexistent}") || project=''
  roots=()
  for root in /tmp "${TMPDIR:-}" "$HOME/.ai"; do
    [[ -n $root ]] && root=$(resolve_dir "$root") && roots+=("$root")
  done
  cwd=$(jq -r '.cwd // empty' <<<"$input")
  base=${cwd:-$PWD}
  # Relative paths after one leading `cd` with a literal path use that path as the base.
  cd_lines=$(grep -E "$start(cd|pushd)([[:space:]]|$)" <<<"$segments" || true)
  if [[ -n $cd_lines ]]; then
    read -ra words <<<"${cd_lines//[\'\"(\{]/}"
    first=$(head -n 1 <<<"$segments")
    target=${words[1]:-}
    [[ $target == '~' || $target == '~/'* ]] && target=$HOME${target#\~}
    [[ $target == /* ]] || target=$base/$target
    if [[ $(wc -l <<<"$cd_lines") -eq 1 && $first =~ $start(cd|pushd)[[:space:]] \
      && -n ${words[1]:-} && ${words[1]} != -* && $target != *['$`~']* ]]; then
      base=$(resolve_dir "$target") || base=''
    else
      base=''
    fi
  fi
fi

if [[ -n $rm_lines ]]; then
  while read -r line; do
    read -ra words <<<"$line"
    started='' opts=1
    for w in "${words[@]}"; do
      w=${w//[\'\"\)\}]/}
      if [[ -z $started ]]; then
        [[ ${w##*[/\\(\{]} == rm ]] && started=1
        continue
      fi
      if [[ -n $opts && $w == -- ]]; then opts=''; continue; fi
      [[ -n $opts && $w == -* ]] && continue
      check_target "$w" rm
    done
  done <<<"$rm_lines"
fi

# find: the start paths come before the first expression. macOS `-f` takes a path.
if [[ -n $find_lines ]]; then
  while read -r line; do
    read -ra words <<<"$line"
    started='' next_path='' paths=()
    for w in "${words[@]}"; do
      w=${w//[\'\"\)\}]/}
      if [[ -z $started ]]; then
        [[ ${w##*[/(\{]} == find ]] && started=1
        continue
      fi
      if [[ -n $next_path ]]; then paths+=("$w"); next_path=''; continue; fi
      if [[ ${#paths[@]} -eq 0 && $w =~ ^-[HLPEXdsx]+$ ]]; then continue; fi
      if [[ $w == -f ]]; then next_path=1; continue; fi
      [[ $w == -* || $w == '(' || $w == '\(' || $w == '!' ]] && break
      paths+=("$w")
    done
    [[ ${#paths[@]} -eq 0 ]] && paths=(.)
    # find deletes only the entries below a start path, so the project itself is fine.
    for w in "${paths[@]}"; do
      check_target "$w" "find -delete" 1 1
    done
  done <<<"$find_lines"
fi

if [[ -n $ask_reason ]]; then
  jq -nc --arg r "Delete outside the allowed directories: ${ask_reason% }" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:$r}}'
fi

exit 0
