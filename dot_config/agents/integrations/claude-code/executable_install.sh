#!/usr/bin/env bash
# Usage: integrations/claude-code/install.sh
# Links CLAUDE.md of this folder to ~/.claude/CLAUDE.md, and the skills/*/ and skills/workflow/*/ of
# the core into ~/.claude/skills/. Installs the plugins that ~/.claude/settings.json enables, from the marketplaces
# that it declares. Then runs the installer of the kamaji clone, which installs the skills and the
# plugin of kamaji. Prints the status of each entry (see README.md, section Sync). If claude is
# not on PATH, prints a skip line and does nothing.
# Exit codes: 0 ok or skipped, 1 error or a failed plugin install.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
core="$(cd "$SCRIPT_DIR/../.." && pwd)"
kamaji="$HOME/src/me/kamaji"

if ! command -v claude >/dev/null; then
  echo "claude-code: claude not on PATH, skipped"
  exit 0
fi

source "$SCRIPT_DIR/install-lib.sh"
mkdir -p "$CLAUDE_DIR"

source="$SCRIPT_DIR/CLAUDE.md"
target="$CLAUDE_DIR/CLAUDE.md"

if [ -L "$target" ] && [ "$(readlink "$target")" = "$source" ]; then
  add_entry "CLAUDE.md" "linked" "$(tilde_path "$source")"
elif [ -L "$target" ] && [[ "$(readlink "$target")" == "$core/"* ]]; then
  ln -sfn "$source" "$target"
  add_entry "CLAUDE.md" "relinked" "$(tilde_path "$source")"
elif [ -e "$target" ] || [ -L "$target" ]; then
  add_entry "CLAUDE.md" "local"
else
  ln -s "$source" "$target"
  add_entry "CLAUDE.md" "NEW" "$(tilde_path "$source")"
fi

link_skills "$core" "skills/*/" "skills/workflow/*/"

for entry in "$CLAUDE_DIR/skills"/*; do
  [ -e "$entry" ] || [ -L "$entry" ] || continue
  base="$(basename "$entry")"
  [ -z "${linked_skills[$base]+x}" ] || continue
  if [ -L "$entry" ] && [[ "$(readlink "$entry")" == "$kamaji/skills/"* ]]; then continue; fi
  add_entry "skills/$base" "local"
done

# Prints the source folder of a plugin from a directory marketplace with a relative plugin source.
# Prints nothing for any other plugin.
directory_plugin_folder() {
  local plugin="$1" settings="$2"
  local name="${plugin%@*}" marketplace="${plugin##*@}"
  local root relative
  root="$(jq -r --arg marketplace "$marketplace" '.extraKnownMarketplaces[$marketplace].source
    | select(.source == "directory") | .path' "$settings")"
  [ -f "$root/.claude-plugin/marketplace.json" ] || return 0
  relative="$(jq -r --arg name "$name" '.plugins[] | select(.name == $name) | .source
    | select(type == "string" and startswith("./"))' "$root/.claude-plugin/marketplace.json")"
  [ -n "$relative" ] || return 0
  (cd "$root/$relative" && pwd -P)
}

settings="$CLAUDE_DIR/settings.json"
if [ -f "$settings" ]; then
  kamaji_marketplace="$(jq -r .name "$kamaji/integrations/.claude-plugin/marketplace.json")"

  while IFS=$'\t' read -r name source; do
    add_marketplace "$name" "$source"
  done < <(jq -r --arg kamaji "$kamaji_marketplace" '.extraKnownMarketplaces // {} | to_entries[]
    | select(.key != $kamaji) | [.key, (.value.source | .repo // .path // .url)] | @tsv' "$settings")

  for plugin in $(jq -r --arg kamaji "$kamaji_marketplace" '.enabledPlugins // {} | to_entries[]
    | select(.value and (.key | endswith("@" + $kamaji) | not)) | .key' "$settings"); do
    if source_folder="$(directory_plugin_folder "$plugin" "$settings")"; then
      install_plugin "$plugin" "$source_folder"
    else
      add_entry "plugins/$plugin" "FAILED" "no plugin folder"
      failed=1
    fi
  done
fi

print_entries
"$kamaji/integrations/claude-code/install.sh" || failed=1
exit "$failed"
