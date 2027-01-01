#!/usr/bin/env bash

# No `pipefail`: `grep -q` stops early, so the command before it can fail on a match.
set -eu

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")

decide() {
  jq -nc --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
  exit 0
}

# Block if the agent has a safe alternative, ask if only the user can decide.
# The agent reads the reason of a block. Only the user sees the reason of an ask.
deny() {
  decide deny "Blocked: $1."$'\n'"Instead: $2."
}

deny_secret() {
  deny "$1" "$2. If that is not enough, ask the user"
}

asks=()
ask() {
  local safer=${2:-}
  asks+=("$1${safer:+$'\n'Safer: $safer}")
}

if printf '%s' "$cmd" | grep -Eq '(curl|wget)[^|]*\|[[:space:]]*(sudo[[:space:]]+)?(/[^[:space:]]*/)?(ba|z|fi)?sh([[:space:]]|$)|((ba|z|fi)?sh([[:space:]]+-[[:alpha:]]*c)?|eval|source)[[:space:]]+["'"'"']?(\$|<)\([[:space:]]*(curl|wget)[[:space:]]'; then
  deny "running a remote download in a shell" "download it to a file, read it, then run it"
fi

# Put each command on its own line.
segments=$(printf '%s' "$cmd" | tr ';&|' '\n')
b='[^[:alnum:]_-]'

if grep -E "(^|$b)(gh|glab)$b" <<<"$segments" | grep -E "${b}auth$b" | grep -E "${b}status($b|$)" \
  | grep -Eq "$b(--show-token|-t)($b|$)"; then
  deny "printing the auth token" "\`auth status\` without \`-t\` or \`--show-token\`"
fi

if grep -E "(^|$b)gh$b" <<<"$segments" | grep -Eq "${b}auth${b}+token($b|$)"; then
  deny_secret "printing the GitHub token" \
    "\`gh auth status\` to check the login, \`gh api\` to call the API"
fi

if grep -E "(^|$b)glab$b" <<<"$segments" | grep -Eq "${b}config${b}+get${b}(.*$b)?token($b|$)"; then
  deny_secret "printing the GitLab token" \
    "\`glab auth status\` to check the login, \`glab api\` to call the API"
fi

if grep -E "(^|$b)git$b" <<<"$segments" | grep -Eq "${b}credential${b}+fill($b|$)"; then
  deny_secret "printing a git credential" "\`git ls-remote origin\` to test the access"
fi

readers='cat|head|tail|less|more|bat|grep|rg|awk|sed|cut|sort|strings|xxd|od|base64|cp|scp|source'
# `ssh -i` and `ssh-add` use the key without printing it.
if grep -E "(^|$b)($readers)$b|<" <<<"$segments" \
  | grep -Eq '\.ssh/id_[[:alnum:]_-]+([^[:alnum:]_.-]|$)'; then
  deny_secret "reading an SSH private key" "the \`.pub\` file, or \`ssh-add -l\`"
fi

secret_files='\.config/glab-cli/config\.yml|\.config/gh/hosts\.yml|\.netrc|\.aws/credentials|\.git-credentials|\.docker/config\.json|\.npmrc'
if grep -E "(^|$b)($readers)$b|<" <<<"$segments" \
  | grep -Eq "(~|\\\$HOME|\\\$\\{HOME\\}|$HOME)/($secret_files)([^[:alnum:]_.-]|$)"; then
  deny_secret "reading a credential file in the home directory" \
    "\`gh auth status\` or \`glab auth status\` to check a login"
fi

secret_names='token|secret|passw(or)?d|api_?key|credential'
# `env | cut -d= -f1` prints only the names.
if sed -E 's/env[[:space:]]*\|[[:space:]]*cut -d= -f1([^[:digit:],-]|$)/\1/g' <<<"$cmd" | tr ';&|' '\n' \
  | grep -Eq "^[[:space:]({]*(env|printenv|export[[:space:]]+-p|set|declare[[:space:]]+-[[:alpha:]]*x)[[:space:]]*$"; then
  deny_secret "printing all environment variables" \
    "\`printenv NAME\` for one value, \`env | cut -d= -f1\` for the names"
fi
if grep -E "(^|$b)(echo|printf|printenv|declare|typeset)$b" <<<"$segments" \
  | grep -Eiq "(\\\$\\{?|printenv[[:space:]]+|-p[[:space:]]+)[[:alnum:]_]*($secret_names)"; then
  deny_secret "printing a secret environment variable" \
    "\`[ -n \"\$NAME\" ] && echo set\` to check that it is set"
fi

# gpg accepts shortened long options, e.g. `--export-secret-k`.
if grep -E "(^|$b)gpg2?$b" <<<"$segments" | grep -Eq "${b}--export-secret"; then
  deny_secret "exporting a GPG secret key" "\`gpg --list-secret-keys\`"
fi

if grep -Eq '\.gnupg/private-keys-v1\.d' <<<"$segments"; then
  deny_secret "reading GPG private key files" "\`gpg --list-secret-keys\`"
fi

# Templates have no secrets. The last word of `cp` is the target, not a read.
if grep -E "(^|$b)($readers)$b" <<<"$segments" \
  | sed -E 's/\.env\.(example|sample)//g; s/^([[:space:]({]*cp[[:space:]].*)[[:space:]][^[:space:]]+$/\1/' \
  | grep -Eq "(^|[[:space:]/'\"])\.env(\.[^[:space:]/'\"]+)?([[:space:]'\"]|$)"; then
  deny_secret "reading a \`.env\` file" "\`.env.example\`"
fi

git_lines=$(grep -E "(^|$b)git$b" <<<"$segments" || true)
# `git restore --staged` without `--worktree` only unstages.
restore_lines=$(grep -E "${b}restore$b" <<<"$git_lines" || true)
discard="${b}(checkout|switch)[[:space:]](.*[[:space:]])?(\.|--|-f|--force|--discard-changes)([[:space:]]|$)"
discard+="|${b}reset[[:space:]](.*[[:space:]])?--hard($b|$)"
if grep -Eq "$discard" <<<"$git_lines" \
  || grep -Ev "[[:space:]](--staged|-S)([[:space:]]|$)" <<<"$restore_lines" | grep -q . \
  || grep -Eq "[[:space:]](--worktree|-W)([[:space:]]|$)" <<<"$restore_lines"; then
  deny "discarding uncommitted changes" \
    "commit them or use \`git stash push\`, or ask the user to run the command"
fi

if grep -E "${b}push$b" <<<"$git_lines" \
  | grep -Eq "[[:space:]](-[[:alpha:]]*f[[:alpha:]]*|--force|\+[^[:space:]]+)([[:space:]]|$)"; then
  deny "force push" "\`--force-with-lease\` on your own branch, or ask the user"
fi

if grep -E "(^|$b)git$b" <<<"$segments" | grep -E "${b}clean($b|$)" \
  | grep -Eq "[[:space:]](-[[:alpha:]]*f|--force)"; then
  deny "\`git clean\` with \`-f\`" "\`git clean -n\` to list the files, then \`rm\` with the paths"
fi

if grep -E "(^|$b)xargs$b" <<<"$segments" | grep -Eq "$b(/bin/)?rm([[:space:]]|$)"; then
  deny "rm through xargs, because the hook cannot see the targets" "\`rm\` with the paths"
fi

if grep -E "(^|$b)security$b" <<<"$segments" | grep -E "${b}find-(generic|internet)-password($b|$)" \
  | grep -Eq "$b-[[:alpha:]]*[wg]"; then
  deny "printing a Keychain secret" "the same command without \`-w\` and \`-g\`"
fi

if grep -E "(^|$b)security$b" <<<"$segments" | grep -E "${b}dump-keychain($b|$)" \
  | grep -Eq "$b-[[:alpha:]]*d"; then
  deny "printing all Keychain secrets" "the same command without \`-d\`"
fi

# `(` and `{` start a subshell or a group.
start='^[[:space:]({]*((do|then|else)[[:space:]]+)?([[:alpha:]_][[:alnum:]_]*=[^[:space:]]*[[:space:]]+)*'
wrappers='((sudo|command|env|nohup|time|nice|exec|eval)[[:space:]]+|(ba|z)?sh[[:space:]]+-c[[:space:]]+)*'

# An ask interrupts the user, so these rules match a command only where it starts, not in text.
run="$start$wrappers[\"']?([^[:space:]\"'=]*/)?"
# Options before a subcommand can have values, e.g. `git -C <dir>`.
opts="([[:space:]]+-[^[:space:]]+([[:space:]]+('[^']*'|\"[^\"]*\"|[^-[:space:]][^[:space:]]*))?)*[[:space:]]+"
end="([[:space:]\"')]|$)"
args="[[:space:]](.*[[:space:]])?"
commands=${cmd//'$('/$'\n'}
commands=$(tr ';&|' '\n' <<<"$commands" | grep -Ev '[[:space:]](--help|-h)([[:space:]]|$)' || true)

runs() {
  grep -Eq "$run$1$end" <<<"$commands"
}

if runs "git${opts}branch${args}(-[[:alpha:]]*D|(-d|--delete)${args}(-f|--force)|(-f|--force)${args}(-d|--delete))"; then
  ask "Deletes a branch even if it is not merged." "\`git branch -d\`"
fi

if runs "git-spice${opts}(branch|b|stack|s|upstack|us)${opts}(delete|d|rm)${args}--force"; then
  ask "Deletes branches even if they are not merged." "the same command without \`--force\`"
fi

if runs "git${opts}stash[[:space:]]+(drop|clear)"; then
  ask "Permanently deletes stashed changes."
fi

if runs "git${opts}push${args}(--delete|-d|[\"']?:[^[:space:]]+)"; then
  ask "Deletes a branch or a tag on the remote."
fi

if grep -E "${run}git${opts}push[[:space:]]" <<<"$commands" \
  | grep -E '[[:space:]]--force-with-lease([=[:space:]]|$)' \
  | grep -Eq "([[:space:]:\"']|refs/heads/)(main|master)$end"; then
  ask "Force-pushes the main branch." "a new commit and a normal push"
fi

if runs "gh${opts}repo${opts}delete"; then
  ask "Permanently deletes a GitHub repo." "\`gh repo archive\`"
fi

if runs "glab${opts}(repo|project)${opts}delete"; then
  ask "Permanently deletes a GitLab project." "\`glab repo update --archive\`"
fi

if runs "gh${opts}pr${opts}merge"; then
  ask "Merges a GitHub PR."
fi

if runs "glab${opts}mr${opts}(merge|accept)"; then
  ask "Merges a GitLab MR."
fi

if runs "glab${opts}mr${opts}(delete|del)"; then
  ask "Permanently deletes a GitLab MR." "\`glab mr close\`"
fi

if runs "chezmoi${opts}destroy"; then
  ask "Permanently deletes dotfiles and their chezmoi source." "\`chezmoi forget\`"
fi

if runs "chezmoi${opts}purge"; then
  ask "Permanently deletes the chezmoi source directory, config, and state."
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

in_temp() {
  local path=$1 root
  for root in "${temp_roots[@]}"; do
    [[ $path == "$root"/* ]] && return 0
  done
  return 1
}

resolve_dir() {
  cd "${1:-/}" 2>/dev/null && pwd -P
}

rm_target_ok() {
  local t=$1 equal_ok=$2 parent prefix dir
  [[ $t == '~' || $t == '~/'* ]] && t=$HOME${t#\~}
  [[ $t == *['$`']* || $t == '~'* ]] && return 2
  if [[ $t != /* ]]; then
    [[ -n $base ]] || return 3
    t=$base/$t
  fi
  if [[ $t == *['*?[']* ]]; then
    prefix=${t%%['*?[']*}
    dir=$(resolve_dir "${prefix%/*}") || return 4
    # `/tmp/foo-*` is fine, `/tmp/*` is not.
    [[ -n ${prefix##*/} && $t != *..* ]] && in_temp "$dir/${prefix##*/}" && return 0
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
  [[ $rc == 1 ]] && outside+=$'\n'"  - $target"
  [[ -n $strict ]] || return 0
  case $rc in
    2) deny "$label on \`$target\`" "a path without variables or command substitution" ;;
    3) deny "$label on \`$target\`, because the command also uses \`cd\`" "an absolute path" ;;
    4) deny "$label on \`$target\`, because the parent directory does not exist" "an existing path" ;;
    5) deny "$label on \`$target\`, because the session start directory is not known" \
      "ask the user to run the command" ;;
  esac
}

rm_lines=$(grep -E "$start$wrappers"'["'"'"']?\\?(/usr)?(/bin/)?rm([[:space:]]|$)' \
  <<<"$segments" || true)
find_lines=$(grep -E "(^|$b)find[[:space:]]" <<<"$segments" \
  | grep -E "[[:space:]](-delete|-exec(dir)?[[:space:]]+(/bin/)?rm)([[:space:]]|$)" || true)
worktree_lines=$(grep -E "${run}git${opts}worktree[[:space:]]+remove${args}(-f|-ff|--force)$end" \
  <<<"$commands" || true)
if grep -E "(^|$b)fd$b" <<<"$segments" \
  | grep -Eq "[[:space:]](-[xX]|--exec(-batch)?)[[:space:]]+(/bin/)?rm([[:space:]]|$)"; then
  deny "rm through fd, because the hook cannot see the targets" \
    "\`find -delete\`, or \`rm\` with the paths"
fi
outside=''
if [[ -n $rm_lines || -n $find_lines || -n $worktree_lines ]]; then
  project=$(resolve_dir "${CLAUDE_PROJECT_DIR:-/nonexistent}") || project=''
  temp_roots=()
  for root in /tmp "${TMPDIR:-}"; do
    [[ -n $root ]] && root=$(resolve_dir "$root") && temp_roots+=("$root")
  done
  roots=("${temp_roots[@]}")
  root=$(resolve_dir "$HOME/.ai") && roots+=("$root")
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
    if [[ $(wc -l <<<"$cd_lines") -eq 1 && $first =~ ^[[:space:]\(\{]*(cd|pushd)[[:space:]] \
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
    started='' options=1
    for w in "${words[@]}"; do
      w=${w//[\'\"\)\}]/}
      if [[ -z $started ]]; then
        [[ ${w##*[/\\(\{]} == rm ]] && started=1
        continue
      fi
      if [[ -n $options && $w == -- ]]; then options=''; continue; fi
      [[ -n $options && $w == -* ]] && continue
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

if [[ -n $outside ]]; then
  ask "Deletes files outside the project:$outside" "\`trash <path>\`"
fi

# A target with a variable gets no decision, as for rm.
if [[ -n $worktree_lines ]]; then
  while read -r line; do
    read -ra words <<<"${line#*[[:space:]]remove[[:space:]]}"
    for w in "${words[@]}"; do
      w=${w//[\'\"\)\}]/}
      [[ $w == -* ]] && continue
      if [[ $w != *['$`']* ]] \
        && ! { [[ $w == /* && $w != *..* ]] && in_temp "$(resolve_dir "${w%/*}")/${w##*/}"; }; then
        ask "Deletes a worktree and its uncommitted changes:"$'\n'"  - $w" \
          "the same command without \`--force\`"
      fi
      break
    done
  done <<<"$worktree_lines"
fi

if [[ ${#asks[@]} -gt 0 ]]; then
  decide ask "$(printf '%s\n' "${asks[@]}")"
fi

exit 0
