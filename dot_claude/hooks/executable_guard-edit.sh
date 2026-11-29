#!/usr/bin/env bash

# Blocks reads of `.env` files, and edits in build output and generated code.
# A deny rule like `Edit(**/build/**)` also blocks Bash `rm` in these paths.
# A deny rule like `Read(**/.env.*)` also blocks the templates `.env.example` and `.env.sample`.

set -euo pipefail

input=$(cat)
tool=$(jq -r '.tool_name // ""' <<<"$input")
path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // ""' <<<"$input")

deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

name=${path##*/}
if [[ $tool == Read ]]; then
  if [[ $name =~ ^\.env(\..+)?$ && ! $name =~ ^\.env\.(example|sample)$ ]]; then
    deny "Blocked: reading a \`.env\` file (\`$path\`)."
  fi
  exit 0
fi

# A `build` directory under `src/` is a source package, not build output.
before_build=${path%%/build/*}
if [[ $path =~ (^|/)generated/ ]] \
  || [[ $path =~ (^|/)build/ && ! $before_build =~ (^|/)src(/|$) ]]; then
  deny "Blocked: editing build output or generated code (\`$path\`). Change the source instead."
fi

exit 0
