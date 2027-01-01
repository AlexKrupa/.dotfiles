#!/usr/bin/env bash
# Usage: build.test.sh
# Tests build.sh with the example model of the skill. Needs `likec4`. No LLM.
# Exit codes: 0 all passed, 1 a failure.
set -uo pipefail

dir="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
failed=0
export XDG_STATE_HOME="$tmp/state"

theme_file="$tmp/state/theme/active.json"
mkdir -p "$(dirname "$theme_file")"
palette() {
  jq -n --arg background "$1" --arg rest "$2" \
    '{$background} + ("surface foreground comment cyan green orange pink purple red yellow" | split(" ") | map({(.): $rest}) | add)'
}
jq -n --argjson dark "$(palette '#101112' '#a0a1a2')" --argjson light "$(palette '#f0f1f2' '#303132')" \
  '{theme: "x", appearance: "dark", palette: $dark, $dark, $light}' >"$theme_file"

check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected '$3', got '$2'"
    failed=1
  fi
}

page="$("$dir/build.sh" "$dir/example.c4" "$tmp/new folder/page.html")"
check "example builds" "$?" 0
check "prints the link of the page" "$page" "file://$tmp/new%20folder/page.html"
check "page selects the change" "$(grep -c '#/view/index/?diff=change' "$tmp/new folder/page.html")" 1
check "arrows have right angles" "$(grep -c 'id:`index`,routing:`ortho`' "$tmp/new folder/page.html")" 1
colors="$(grep -oE "scheme='(dark|light)'\] \{ --theme-background: #[0-9a-f]{6}" "$tmp/new folder/page.html" | tr '\n' ' ')"
check "page has the colors of both themes" "$colors" \
  "scheme='dark'] { --theme-background: #101112 scheme='light'] { --theme-background: #f0f1f2 "

sed 's/checkout -\[depends\]-> legacy/checkout -[depends]-> missing/' "$dir/example.c4" >"$tmp/bad.c4"
error="$("$dir/build.sh" "$tmp/bad.c4" "$tmp/bad.html" 2>&1 >/dev/null)"
check "invalid model fails" "$?" 1
check "error has the reason" "$(grep -c "named 'missing'" <<<"$error")" 1
check "invalid model makes no page" "$([ -e "$tmp/bad.html" ] && echo page || echo none)" none

"$dir/build.sh" "$tmp/none.c4" "$tmp/none.html" 2>/dev/null
check "missing model is a usage error" "$?" 1

mv "$theme_file" "$tmp/active.json"
error="$("$dir/build.sh" "$dir/example.c4" "$tmp/none.html" 2>&1 >/dev/null)"
check "missing theme file is not an error of the model" "$?" 4
check "error has the path of the theme file" "$(grep -c "cannot read the theme file $theme_file" <<<"$error")" 1

jq 'del(.light.red)' "$tmp/active.json" >"$theme_file"
"$dir/build.sh" "$dir/example.c4" "$tmp/none.html" 2>/dev/null
check "theme file without a color is not an error of the model" "$?" 4
check "invalid theme file makes no page" "$([ -e "$tmp/none.html" ] && echo page || echo none)" none
mv "$tmp/active.json" "$theme_file"

PATH=/usr/bin:/bin "$BASH" "$dir/build.sh" "$dir/example.c4" "$tmp/none.html" 2>/dev/null
check "missing likec4 has its own exit code" "$?" 4
check "failures are in the log" "$(grep -c 'LikeC4 failed' "$tmp/state/diagram-renderer/log")" 4

exit "$failed"
