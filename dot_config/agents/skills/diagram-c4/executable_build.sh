#!/usr/bin/env bash
# Usage: build.sh <model.c4> <page.html>
# Validates a LikeC4 model and builds it into one HTML file. The page opens the view `index` with the
# diff `change` selected, in the colors of theme.css, and follows the light or dark mode of the system.
# Prints the `file://` link of the page. Needs `likec4` on PATH.
# The work files stay in the temporary folder of the system.
# Exit codes: 0 ok. 1 wrong arguments, an invalid model, or a failed build, with the errors on
# stderr. 4 `likec4` is not installed. Errors also go to the log of diagram-renderer.
set -euo pipefail

if [ $# -ne 2 ] || [ ! -f "$1" ]; then
  echo "usage: build.sh <model.c4> <page.html>" >&2
  exit 1
fi
model=$1
page=$2

log="${XDG_STATE_HOME:-$HOME/.local/state}/diagram-renderer/log"
fail() {
  echo "build.sh: $model: $1" >&2
  mkdir -p "$(dirname "$log")"
  echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) LikeC4 failed: $(tr '\n' ' ' <<<"$1")[$model]" >>"$log"
  exit "${2:-1}"
}

command -v likec4 >/dev/null || fail "likec4 is not installed" 4

work="$(mktemp -d)"
mkdir "$work/model"
cp "$model" "$work/model/model.c4"
# Right-angle arrows, as in the pictures of diagram-renderer.
echo '{"name": "change", "styles": {"defaults": {"view": {"routing": "ortho"}}}}' >"$work/model/likec4.config.json"

run() {
  if NO_COLOR=1 likec4 "$@" >"$work/log" 2>&1; then return; fi
  fail "$(grep -vE ' INF |^[[:space:]]*$' "$work/log" || cat "$work/log")"
}

run validate "$work/model"
run build --output-single-file --build-webcomponent false -o "$work/site" "$work/model"

# LikeC4 has no option for the first view, and `open` drops the hash of a file URL.
start='<script>location.hash ||= "#/view/index/?diff=change"</script>'
style="<style>$(cat "$(dirname "$0")/theme.css")</style>"
mkdir -p "$(dirname "$page")"
START="$start$style" perl -pe '$done ||= s/<head>/<head>$ENV{START}/' "$work/site/index.html" >"$page"
if ! grep -qF "$start" "$page"; then
  fail "no <head> in the page of LikeC4, so the change is not selected and the colors are missing"
fi
path="$(cd "$(dirname "$page")" && pwd)/$(basename "$page")"
printf 'file://%s\n' "${path// /%20}"
