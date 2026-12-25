#!/usr/bin/env bash
# Proves that the setup uses no script, workflow, or skill of the kamaji clone by its path, and
# sources no file of it. The setup is ~/.config/agents and the other dotfiles with a path of the clone,
# ~/src/me/kamaji. It can use the program `kamaji`, and integrations/ and references/ of the clone.
# Only the installer links the skills of the clone.
set -u

config=$HOME/.config
places=()
for place in "$config"/{agents,herdr,rex,fish,nono,kamaji} "$HOME"/.claude/{hooks,mods,output-styles,settings.json}; do
  [[ ! -e $place ]] || places+=("$place")
done
fail=0

# Usage: none NAME PATTERN. Fails if a line of the setup matches the pattern.
none() {
  local lines
  lines=$(grep -rnIE -D skip "$2" "${places[@]}" --exclude-dir={.git,__pycache__,session-snapshots,github} \
    --exclude='*.log' --exclude={plugins,session}.json |
    grep -vE "^$config/agents/(kamaji-boundary\.test\.sh:|integrations/[^/]+/install(\.test)?\.sh:)")
  if [[ -n $lines ]]; then
    printf 'FAIL %s\n%s\n' "$1" "$lines"
    fail=1
  else
    echo "ok   $1"
  fi
}

none "no path to a script, the workflow, or a skill of kamaji" 'kamaji( root\))?["}]*/(bin|workflow|skills)([^[:alnum:]_-]|$)'
none "no source of a file of kamaji" '(^|[;&|[:space:]])(source|\.)[[:space:]]+[^;&|]*kamaji( root\))?["}]*/'

exit $fail
