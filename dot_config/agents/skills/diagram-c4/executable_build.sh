#!/usr/bin/env bash
# Usage: build.sh <model.c4> <page.html>
# Validates a LikeC4 model and builds it into one HTML file. The page opens the view `index` with the
# diff `change` selected. Prints the absolute path of the page. Needs `likec4` on PATH.
# The work files stay in the temporary folder of the system.
# Exit codes: 0 ok. 1 the model is invalid or the build failed, with the errors on stderr.
# 2 wrong arguments.
set -euo pipefail

if [ $# -ne 2 ] || [ ! -f "$1" ]; then
  echo "usage: build.sh <model.c4> <page.html>" >&2
  exit 2
fi
model=$1
page=$2

work="$(mktemp -d)"
mkdir "$work/model"
cp "$model" "$work/model/model.c4"

run() {
  if NO_COLOR=1 likec4 "$@" >"$work/log" 2>&1; then return; fi
  grep -vE ' INF |^[[:space:]]*$' "$work/log" >&2 || cat "$work/log" >&2
  exit 1
}

run validate "$work/model"
run build --output-single-file --build-webcomponent false --theme dark -o "$work/site" "$work/model"

# LikeC4 has no option for the first view, and `open` drops the hash of a file URL.
start='<script>location.hash ||= "#/view/index/?diff=change"</script>'
mkdir -p "$(dirname "$page")"
START="$start" perl -pe '$done ||= s/<head>/<head>$ENV{START}/' "$work/site/index.html" >"$page"
if ! grep -qF "$start" "$page"; then
  echo "build.sh: no <head> in the page of LikeC4, so the change is not selected" >&2
  exit 1
fi
printf '%s/%s\n' "$(cd "$(dirname "$page")" && pwd)" "$(basename "$page")"
