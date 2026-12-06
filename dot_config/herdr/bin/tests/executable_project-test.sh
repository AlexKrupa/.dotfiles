#!/bin/sh
# Tests bin/project. A fake herdr on PATH prints fixed pane and workspace lists, with the
# workspace in $FOCUSED as the focused one, and logs focus and create calls.
script=$(cd "$(dirname "$0")/.." && pwd)/project
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
fail=0

check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
    fail=1
  fi
}

mkdir -p "$tmp/bin" "$tmp/home/.config/herdr" "$tmp/notes" "$tmp/other" "$tmp/new"
printf '%s\n' "$tmp/notes" "$tmp/new" >"$tmp/home/.config/herdr/projects.local"
cat >"$tmp/bin/herdr" <<EOF
#!/bin/sh
case "\$1 \$2" in
  'pane list')
    echo '{"result":{"panes":[{"pane_id":"w1:p1","workspace_id":"w1","cwd":"$tmp/notes"},{"pane_id":"w2:p1","workspace_id":"w2","cwd":"$tmp/other"}]}}' ;;
  'workspace list')
    for id in w1 w2; do
      [ "\$id" = "\$FOCUSED" ] && f=true || f=false
      printf '{"workspace_id":"%s","focused":%s}\n' "\$id" "\$f"
    done | jq -s '{result: {workspaces: .}}' ;;
  *) echo "\$*" >>"$tmp/calls" ;;
esac
EOF
chmod +x "$tmp/bin/herdr"

press() { # press <n> <focused workspace>
  : >"$tmp/calls"
  HOME=$tmp/home PATH=$tmp/bin:$PATH FOCUSED=$2 "$script" "$1"
  cat "$tmp/calls"
}

check "a press in the project workspace with no saved workspace does nothing" \
  "" "$(press 1 w1)"
check "a press from another workspace focuses the project" \
  "workspace focus w1" "$(press 1 w2)"
check "a second press focuses the workspace of the first press" \
  "workspace focus w2" "$(press 1 w1)"
rm -rf "$tmp/home/.local"
check "a press for a project with no workspace creates one" \
  "workspace create --cwd $tmp/new --label new --focus" "$(press 2 w2)"
check "a create saves the workspace that was focused" \
  "workspace focus w2" "$(press 1 w1)"

exit $fail
