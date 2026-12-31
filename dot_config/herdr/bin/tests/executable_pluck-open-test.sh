#!/bin/sh
# Tests the review action of pluck-open. A fake hunk.sh in $HOME logs its arguments.
script=$(cd "$(dirname "$0")/.." && pwd)/pluck-open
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

mkdir -p "$tmp/home/.config/agents/bin" "$tmp/work/src"
cat >"$tmp/home/.config/agents/bin/hunk.sh" <<'EOF'
#!/bin/sh
printf '%s|' "HERDR_ENV=$HERDR_ENV" "$@"
EOF
chmod +x "$tmp/home/.config/agents/bin/hunk.sh"
: >"$tmp/work/src/a.kt"

review() { # review <match>
  (cd "$tmp/work" && printf '%s' "$1" |
    HOME=$tmp/home HERDR_PLUCK_ACTION=review HERDR_PLUCK_PANE_ID=w1:p1 "$script" 2>&1)
}

check "review of a path opens it in Hunk next to the source pane" \
  "HERDR_ENV=1|file|w1:p1|$tmp/work/src/a.kt||" "$(review src/a.kt)"
check "review of path:line opens Hunk at the line" \
  "HERDR_ENV=1|file|w1:p1|$tmp/work/src/a.kt|42|" "$(review src/a.kt:42)"
check "review of path:line:column opens Hunk at the line" \
  "HERDR_ENV=1|file|w1:p1|$tmp/work/src/a.kt|42|" "$(review src/a.kt:42:5)"

out=$(review src/missing.kt); code=$?
check "review of a path that is not a file: exit 1 and an error" \
  "1 pluck-open: cannot review src/missing.kt: not a file" "$code $out"

exit $fail
