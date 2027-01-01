#!/usr/bin/env bash

# No `-e`: if one rule fails, the others must still run.
# No `pipefail`: `grep -q` stops early, so the command before it can fail on a match.
set -u

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
here=${BASH_SOURCE[0]%/*}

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

shell_end="([][:space:];&|)\"'\`]|\$)"
if printf '%s' "${cmd//\\$'\n'/ }" | grep -Eq "(curl|wget)[^|]*\|[[:space:]]*(sudo[[:space:]]+)?(/[^[:space:]]*/)?(ba|z|fi)?sh$shell_end|((ba|z|fi)?sh([[:space:]]+-[[:alpha:]]*c)?|eval|source)[[:space:]]+[\"']?(\\$|<)\([[:space:]]*(curl|wget)[[:space:]]"; then
  deny "running a remote download in a shell" "download it to a file, read it, then run it"
fi

# One simple command per line, then a tab and the command that reads its output.
parsed=$(/usr/bin/perl "$here/guard-commands.pl" <<<"$cmd") \
  || ask "The guard hook cannot parse this command, so it did not check all of it."
commands=$(cut -f 1 <<<"$parsed")

# Rules for secrets. They also match text inside a word, e.g. `ssh host "cat .env"`.
segments=$(tr '\037' ' ' <<<"$commands")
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
# `<` is an input redirection.
read_lines=$(grep -E "(^|$b)($readers)$b|^<" <<<"$segments")

# `-i <key>` uses the key without printing it.
if sed -E 's/ -i ?[^ ]*\.ssh\/id_[^ ]*//g' <<<"$read_lines" \
  | grep -Eq '\.ssh/id_[[:alnum:]_-]+([^[:alnum:]_.-]|$)'; then
  deny_secret "reading an SSH private key" "the \`.pub\` file, or \`ssh-add -l\`"
fi

secret_files='\.config/glab-cli/config\.yml|\.config/gh/hosts\.yml|\.netrc|\.aws/credentials|\.git-credentials|\.docker/config\.json|\.npmrc'
if grep -Eq "(~|\\\$HOME|\\\$\\{HOME\\}|$HOME)/($secret_files)([^[:alnum:]_.-]|$)" <<<"$read_lines"; then
  deny_secret "reading a credential file in the home directory" \
    "\`gh auth status\` or \`glab auth status\` to check a login"
fi

# Templates have no secrets. The last word of `cp` is the target, not a read.
if sed -E 's/\.env\.(example|sample)//g; s/^(cp .*) [^ ]+$/\1/' <<<"$read_lines" \
  | grep -Eq "(^|[[:space:]/'\"])\.env(\.[^[:space:]/'\"]+)?([[:space:]'\"]|$)"; then
  deny_secret "reading a \`.env\` file" "\`.env.example\`"
fi

# `env | cut -d= -f1` prints only the names.
if grep -E $'^(env|printenv|export -p|set|declare -[[:alpha:]]*x)\t' <<<"$parsed" \
  | grep -Evq $'\tcut -d ?= -f ?1$'; then
  deny_secret "printing all environment variables" \
    "\`printenv NAME\` for one value, \`env | cut -d= -f1\` for the names"
fi

secret_names='token|secret|passw(or)?d|api_?key|credential'
# A login command reads the secret from the pipe and does not print it.
# `${NAME:+set}` does not print the value.
if grep -Ev $'\t(.* --(password-stdin|with-token)|gh secret set)( |$)' <<<"$parsed" \
  | cut -f 1 | tr '\037' ' ' | sed -E 's/\$\{[[:alnum:]_]+:?\+[^}]*\}//g' \
  | grep -E "(^|$b)(echo|printf|printenv|declare|typeset)$b" \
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

if grep -E "(^|$b)security$b" <<<"$segments" | grep -E "${b}find-(generic|internet)-password($b|$)" \
  | grep -Eq "$b-[[:alpha:]]*[wg]"; then
  deny "printing a Keychain secret" "the same command without \`-w\` and \`-g\`"
fi

if grep -E "(^|$b)security$b" <<<"$segments" | grep -E "${b}dump-keychain($b|$)" \
  | grep -Eq "$b-[[:alpha:]]*d"; then
  deny "printing all Keychain secrets" "the same command without \`-d\`"
fi

# The other rules match a command from its start, so they do not match text.
# Options before a subcommand can have values, e.g. `git -C <dir>`.
opts='( (-[CcRSD]|--(repo|git-dir|work-tree|dir|source|destination|config)) [^ ]+| -[^ ]+)* '
end='( |$)'

runs() {
  grep -Eq "^$1$end" <<<"$commands"
}

# `git restore --staged` without `--worktree` only unstages.
restore_lines=$(grep -E "^git${opts}restore$end" <<<"$commands")
if runs "git${opts}(checkout|switch) (.* )?(\./?|--|-[[:alpha:]]*f|--force|--discard-changes)" \
  || runs "git${opts}reset (.* )?--hard" \
  || grep -Ev " (--staged|-S)$end" <<<"$restore_lines" | grep -q . \
  || grep -Eq " (--worktree|-W)$end" <<<"$restore_lines"; then
  deny "discarding uncommitted changes" \
    "commit them or use \`git stash push\`, or ask the user to run the command"
fi

if runs "git${opts}push (.* )?(-[[:alpha:]]*f[[:alpha:]]*|--force|\+[^ ]+)"; then
  deny "force push" "\`--force-with-lease\` on your own branch, or ask the user"
fi

spice="git-spice${opts}(branch|b|stack|s|upstack|us|downstack|ds)${opts}"
if runs "$spice(submit|s) (.* )?--force"; then
  deny "force push without safety checks" "the same command without \`--force\`, or ask the user"
fi

if runs "git${opts}clean (.* )?(-[[:alpha:]]*f[[:alpha:]]*|--force)"; then
  deny "\`git clean\` with \`-f\`" "\`git clean -n\` to list the files, then \`rm\` with the paths"
fi

if runs "xargs rm" || grep -Eq "^xargs (ba|z)?sh .*[^[:alnum:]_-]rm"$'\x1f' <<<"$commands"; then
  deny "rm through xargs, because the hook cannot see the targets" "\`rm\` with the paths"
fi

if runs "fd (.* )?(-[xX]|--exec(-batch)?) ([^ ]*/)?rm"; then
  deny "rm through fd, because the hook cannot see the targets" \
    "\`find -delete\`, or \`rm\` with the paths"
fi

asks_for() {
  local pattern=$1
  shift
  grep -E "^$pattern$end" <<<"$commands" | grep -Evq " (--help|-h)$end" && ask "$@"
}

asks_for "git${opts}branch (.* )?(-[[:alpha:]]*D[[:alpha:]]*|(-d|--delete) (.* )?(-f|--force)|(-f|--force) (.* )?(-d|--delete))" \
  "Deletes a branch even if it is not merged." "\`git branch -d\`"
asks_for "git-spice${opts}(branch|b)${opts}(delete|d|rm) (.* )?--force" \
  "Deletes branches even if they are not merged." "the same command without \`--force\`"
asks_for "git-spice${opts}(stack|s|upstack|us)${opts}(delete|d) (.* )?--force" \
  "Deletes several branches of a stack, even if they are not merged." \
  "\`git-spice branch delete\` for each branch"
asks_for "$spice(merge|m)" "Merges branches into trunk with git-spice."
asks_for "git${opts}stash (drop|clear)" "Permanently deletes stashed changes."
asks_for "git${opts}push (.* )?(--delete|-d|:[^ ]+)" "Deletes a branch or a tag on the remote."
lease='--force-with-lease(=[^ ]*)?'
trunk='([^ ]*:)?(refs/heads/)?(main|master)'
asks_for "git${opts}push (.* )?($lease (.* )?$trunk|$trunk (.* )?$lease)" \
  "Force-pushes the main branch." "a new commit and a normal push"
asks_for "gh${opts}repo${opts}delete" "Permanently deletes a GitHub repo." "\`gh repo archive\`"
asks_for "glab${opts}(repo|project)${opts}delete" \
  "Permanently deletes a GitLab project." "\`glab repo update --archive\`"
asks_for "gh${opts}pr${opts}merge" "Merges a GitHub PR."
asks_for "glab${opts}mr${opts}(merge|accept)" "Merges a GitLab MR."
asks_for "glab${opts}mr${opts}(delete|del)" "Permanently deletes a GitLab MR." "\`glab mr close\`"
asks_for "chezmoi${opts}destroy" \
  "Permanently deletes dotfiles and their chezmoi source." "\`chezmoi forget\`"
asks_for "chezmoi${opts}purge" \
  "Permanently deletes the chezmoi source directory, config, and state."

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
      parent=$(resolve_dir "${t%/*}") || return 4
      dir=$parent/${t##*/}
      ;;
  esac
  inside "$dir" "$equal_ok"
}

# A target that rm cannot resolve gets no decision: the permission mode decides.
# find gets a block, because the `Bash(find *)` allow rule skips the permission mode.
outside=''
check_target() {
  local target=$1 label=$2 strict=${3:-} equal_ok=${4:-} rc=0
  rm_target_ok "$target" "$equal_ok" || rc=$?
  [[ $rc == 1 ]] && outside+=$'\n'"  - $target"
  [[ -n $strict ]] || return 0
  case $rc in
    2) deny "$label on \`$target\`" "a path without variables or command substitution" ;;
    3) deny "$label on \`$target\`, because the hook cannot resolve the \`cd\` before it" "an absolute path" ;;
    4) deny "$label on \`$target\`, because the parent directory does not exist" "an existing path" ;;
    5) deny "$label on \`$target\`, because the session start directory is not known" \
      "ask the user to run the command" ;;
  esac
}

check_rm() {
  local options=1 word
  for word; do
    if [[ -n $options && $word == -- ]]; then options=''; continue; fi
    [[ -n $options && $word == -* ]] || check_target "$word" rm
  done
}

# The start paths come before the first expression. macOS `-f` takes a path.
check_find() {
  local next_path='' paths=() word
  for word; do
    if [[ -n $next_path ]]; then paths+=("$word"); next_path=''; continue; fi
    if [[ ${#paths[@]} -eq 0 && $word =~ ^-[HLPEXdsx]+$ ]]; then continue; fi
    if [[ $word == -f ]]; then next_path=1; continue; fi
    [[ $word == -* || $word == '(' || $word == '!' ]] && break
    paths+=("$word")
  done
  [[ ${#paths[@]} -eq 0 ]] && paths=(.)
  # find deletes only the entries below a start path, so the project itself is fine.
  for word in "${paths[@]}"; do
    check_target "$word" "find -delete" 1 1
  done
}

# The base of relative paths. It is empty if the directory is not known.
change_base() {
  local target=${2-$HOME}
  [[ $target == '~' || $target == '~/'* ]] && target=$HOME${target#\~}
  [[ $target == /* || -z $base ]] || target=$base/$target
  if [[ $1 != popd && $target == /* && ${2-} != -* && $target != *['$`~*?[{']* ]]; then
    base=$(resolve_dir "$target") || base=''
  else
    base=''
  fi
}

worktree_lines=$(grep -E "^git${opts}worktree remove (.* )?(-f|-ff|--force)$end" <<<"$commands")
path_lines=$(grep -E "^(rm|cd|pushd|popd|[()])$end|^find (.* )?(-delete|-exec(dir)? ([^ ]*/)?rm)$end" <<<"$commands")
if [[ -n $worktree_lines ]] || grep -Eq '^(rm|find)' <<<"$path_lines"; then
  project=$(resolve_dir "${CLAUDE_PROJECT_DIR:-/nonexistent}") || project=''
  temp_roots=()
  for root in /tmp "${TMPDIR:-}"; do
    [[ -n $root ]] && root=$(resolve_dir "$root") && temp_roots+=("$root")
  done
  roots=("${temp_roots[@]}")
  root=$(resolve_dir "$HOME/.ai") && roots+=("$root")
  cwd=$(jq -r '.cwd // empty' <<<"$input")
  base=${cwd:-$PWD}
  # `(` and `)` are a subshell. After it, the directory is the same as before.
  bases=()
  while read -ra words; do
    words=("${words[@]//$'\x1f'/ }")
    case ${words[0]-} in
      '(') bases+=("$base") ;;
      ')') base=${bases[-1]}; unset 'bases[-1]' ;;
      cd | pushd | popd) change_base "${words[@]}" ;;
      rm) check_rm "${words[@]:1}" ;;
      find) check_find "${words[@]:1}" ;;
    esac
  done <<<"$path_lines"
fi

if [[ -n $outside ]]; then
  ask "Deletes files outside the project:$outside" "\`trash <path>\`"
fi

# A target with a variable gets no decision, as for rm.
if [[ -n $worktree_lines ]]; then
  while read -r line; do
    read -ra words <<<"${line#* remove }"
    for word in "${words[@]//$'\x1f'/ }"; do
      [[ $word == -* ]] && continue
      if [[ $word != *['$`']* ]] \
        && ! { [[ $word == /* && $word != *..* ]] && in_temp "$(resolve_dir "${word%/*}")/${word##*/}"; }; then
        ask "Deletes a worktree and its uncommitted changes:"$'\n'"  - $word" \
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
