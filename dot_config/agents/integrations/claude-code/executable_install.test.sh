#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/install.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

# The fake claude answers `plugin list --json` from $FIXTURE and logs the other calls. With
# FAKE_HEAL set, `plugin install` copies the source folder over the install path. With
# FAKE_FAIL_KAMAJI set, the marketplace of kamaji fails.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/claude" <<'FAKE'
#!/usr/bin/env bash
if [ "$1 $2 $3" = "plugin list --json" ]; then cat "$FIXTURE"; exit 0; fi
echo "$*" >>"$FAKE_LOG"
if [ "$1 $2" = "plugin install" ] && [ -n "${FAKE_HEAL-}" ]; then
  rm -rf "$COPY" && cp -R "$SOURCE" "$COPY"
fi
if [ -n "${FAKE_FAIL_KAMAJI-}" ] && [[ "$*" == *"/kamaji/integrations "* ]]; then exit 1; fi
FAKE
chmod +x "$tmp/bin/claude"

core=$(cd "$here/../.." && pwd)
kamaji="$HOME/src/me/kamaji"
source_dir="$tmp/plugin-source"
marketplace="$tmp/marketplace"
export CLAUDE_CONFIG_DIR="$tmp/config" FIXTURE="$tmp/fixture.json" FAKE_LOG="$tmp/calls.log"
export SOURCE="$source_dir" COPY="$tmp/cache/sample"
export PATH="$tmp/bin:$PATH"

# setup: a directory marketplace whose plugin sample is a symlink to the source folder, and a
# user config that enables it and the plugin of kamaji.
mkdir -p "$source_dir/hooks" "$marketplace/.claude-plugin" "$CLAUDE_CONFIG_DIR"
echo '{"hooks":{}}' >"$source_dir/hooks/hooks.json"
ln -s "$source_dir" "$marketplace/sample"
cat >"$marketplace/.claude-plugin/marketplace.json" <<JSON
{"name":"local-pins","plugins":[{"name":"sample","source":"./sample"}]}
JSON
cat >"$CLAUDE_CONFIG_DIR/settings.json" <<JSON
{
  "extraKnownMarketplaces": {"local-pins": {"source": {"source": "directory", "path": "$marketplace"}},
    "agents": {"source": {"source": "directory", "path": "$kamaji/integrations"}}},
  "enabledPlugins": {"sample@local-pins": true, "kamaji@agents": true}
}
JSON

# run <install path>: lists sample at the install path and kamaji at its source folder, runs
# install.sh, sets code and out.
run() {
  jq -n --arg path "$1" --arg kamaji "$kamaji/integrations/claude-code" \
    '[{id: "sample@local-pins", scope: "user", installPath: $path},
      {id: "kamaji@agents", scope: "user", installPath: $kamaji}]' >"$FIXTURE"
  : >"$FAKE_LOG"
  out=$("$script" 2>&1); code=$?
}

# The plugin line of the output, with the column padding squeezed.
plugin_line() { grep '^plugins/sample' <<<"$out" | tr -s ' '; }

fresh_copy() {
  rm -rf "$COPY"
  mkdir -p "$(dirname "$COPY")"
  cp -R "$source_dir" "$COPY"
}

fresh_copy
echo '{"hooks":{"old":[]}}' >"$COPY/hooks/hooks.json"
run "$COPY"
check "a cache copy that differs from the source: exit 1" 1 "$code"
check "a cache copy that differs from the source: STALE line" \
  "plugins/sample@local-pins STALE -> $COPY" "$(plugin_line)"
check "a cache copy that differs from the source: one reinstall" \
  $'plugin uninstall sample@local-pins --scope user\nplugin install sample@local-pins --scope user' \
  "$(grep '^plugin \(un\)\?install' "$FAKE_LOG")"

fresh_copy
run "$COPY"
check "a cache copy equal to the source: exit 0" 0 "$code"
check "a cache copy equal to the source: installed" \
  "plugins/sample@local-pins installed" "$(plugin_line)"
check "a cache copy equal to the source: no reinstall" "" \
  "$(grep '^plugin \(un\)\?install' "$FAKE_LOG")"

run "$source_dir"
check "an install path that is the source folder: exit 0" 0 "$code"
check "an install path that is the source folder: installed" \
  "plugins/sample@local-pins installed" "$(plugin_line)"
check "an install path that is the source folder: no reinstall" "" \
  "$(grep '^plugin \(un\)\?install' "$FAKE_LOG")"

fresh_copy
echo '{"hooks":{"old":[]}}' >"$COPY/hooks/hooks.json"
FAKE_HEAL=1 run "$COPY"
check "a differing copy that the reinstall fixes: exit 0" 0 "$code"
check "a differing copy that the reinstall fixes: installed" \
  "plugins/sample@local-pins installed" "$(plugin_line)"

rm "$marketplace/sample"
ln -s "$tmp/missing" "$marketplace/sample"
run "$COPY"
check "a plugin folder that is missing: exit 1" 1 "$code"
check "a plugin folder that is missing: FAILED line" \
  "plugins/sample@local-pins FAILED -> no plugin folder" "$(plugin_line)"

rm "$marketplace/sample"
ln -s "$source_dir" "$marketplace/sample"
skills="$CLAUDE_CONFIG_DIR/skills"
ln -sfn "$core/skills/hub/" "$skills/hub"
ln -sfn "$core/old/skills/refine/" "$skills/refine"
ln -sfn "$core/old/skills/work/" "$skills/work"
ln -sfn "$core/skills/missing/" "$skills/missing"
ln -s "$tmp/other/" "$skills/other"
run "$source_dir"
check "all entries ok: exit 0" 0 "$code"
check "a skill of the setup: a link" "$core/skills/review-me/" "$(readlink "$skills/review-me")"
check "a skill of the workflow: a link with no group folder" "$core/skills/workflow/develop/" \
  "$(readlink "$skills/develop")"
check "the group folder: no link" no "$([ -L "$skills/workflow" ] && echo yes || echo no)"
check "a skill that moved inside the setup: relinked" "$core/skills/workflow/refine/" \
  "$(readlink "$skills/refine")"
check "a link with no source: removed" no "$([ -L "$skills/missing" ] && echo yes || echo no)"
check "a link to another place: one local line" 1 "$(grep -c '^skills/other .*local' <<<"$out")"
check "a skill that moved from the setup to kamaji: a link to the clone" "$kamaji/skills/hub/" \
  "$(readlink "$skills/hub")"
check "a skill of a deleted folder that moved to kamaji: a link to the clone" "$kamaji/skills/work/" \
  "$(readlink "$skills/work")"
check "kamaji: one marketplace call" 1 \
  "$(grep -c "marketplace add $kamaji/integrations " "$FAKE_LOG")"
check "kamaji: its plugin line" "plugins/kamaji@agents installed" \
  "$(grep '^plugins/kamaji' <<<"$out" | tr -s ' ')"

FAKE_FAIL_KAMAJI=1 run "$source_dir"
check "a failure in the installer of kamaji: exit 1" 1 "$code"

exit $fail
