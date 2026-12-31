#!/usr/bin/env bash
set -u

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P) || exit 1
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"
  else printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"; fail=1; fi
}

# The script finds mux.sh in its own folder, so the copy gets a fake one there. The fake logs each
# call on one line. tab-split gives the pane S. agent-prompt writes the text to $MOCK_PROMPT, or with
# MOCK_PROMPT_FAIL prints it to stderr and exits 1.
mkdir -p "$tmp/script" "$tmp/bin" "$tmp/hunk-bin" "$tmp/t"
cp "$here/hunk.sh" "$tmp/script/hunk.sh"
script=$tmp/script/hunk.sh
cat >"$tmp/script/mux.sh" <<'EOF2'
#!/bin/sh
case $1 in
  agent-prompt)
    if [ -n "${MOCK_PROMPT_FAIL:-}" ]; then echo "$MOCK_PROMPT_FAIL" >&2; exit 1; fi
    echo "agent-prompt $2" >>"$MOCK_LOG"
    printf '%s' "$3" >"$MOCK_PROMPT"
    exit ;;
esac
printf '%s\n' "$*" >>"$MOCK_LOG"
case $1 in
  pane-cwd) echo /cwd ;;
  tab-split) echo S ;;
  pane-current) echo "$MOCK_PANE" ;;
esac
EOF2

# The parent is $MOCK_PARENT, or main with --trunk. With no MOCK_PARENT, it fails.
cat >"$tmp/script/git-diff-context.sh" <<'EOF2'
#!/bin/sh
case $* in *--trunk*) echo "parent: main"; exit ;; esac
[ -n "${MOCK_PARENT:-}" ] || { echo "no parent" >&2; exit 1; }
echo "parent: $MOCK_PARENT"
EOF2

# `hunk session list` has one session, S1, for the PID in $MOCK_HUNK_PID. The Hunk of a pane is a
# symlink to sleep with the name hunk, because the script finds it with `pgrep -x hunk`.
cat >"$tmp/bin/hunk" <<'EOF2'
#!/bin/sh
case "$1 $2" in
  "session list")
    if [ -n "${MOCK_NO_SESSION:-}" ]; then echo '{"sessions":[]}'; exit; fi
    printf '{"sessions":[{"pid":1,"sessionId":"other"},{"pid":%s,"sessionId":"S1"}]}\n' \
      "$MOCK_HUNK_PID" ;;
  "session comment") printf '%s\n' "$MOCK_COMMENTS" ;;
  *) printf 'hunk %s\n' "$*" >>"$MOCK_LOG"
    [ "$1" != patch ] || cp "$2" "$MOCK_PATCH" ;;
esac
EOF2
chmod +x "$tmp"/script/*.sh "$tmp/bin/hunk"
ln -s /bin/sleep "$tmp/hunk-bin/hunk"

export PATH="$tmp/bin:$PATH" TMPDIR=$tmp/t MOCK_LOG=$tmp/calls.log MOCK_PROMPT=$tmp/prompt \
  MOCK_PATCH=$tmp/patch
unset MOCK_PARENT

repo=$tmp/repo
git init -q -b main "$repo"
cd "$repo" || exit 1
git config user.name test
git config user.email test@example.invalid
git config commit.gpgsign false
git commit -q --allow-empty -m base
git switch -q -c parent && git commit -q --allow-empty -m parent
git switch -q -c feature && git commit -q --allow-empty -m feature
main=$(git rev-parse main) parent=$(git rev-parse parent) head=$(git rev-parse HEAD)

# Usage: hunk_pane PANE AGENT BASE. Makes the state dir of an open Hunk pane with a live Hunk.
hunk_pane() {
  local dir=$TMPDIR/hunk-panes/$1
  kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
  rm -rf "$TMPDIR/hunk-panes"
  mkdir -p "$dir"
  "$tmp/hunk-bin/hunk" 60 &
  export MOCK_HUNK_PID=$!
  printf '%s\n' "$1" >"$dir/pane"
  printf '%s\n' "$2" >"$dir/agent"
  printf '%s\n' "$3" >"$dir/base"
  printf '%s\n' "$repo" >"$dir/repo"
  printf '%s\n' "$$" >"$dir/pid"
}

: >"$MOCK_LOG"
"$script" branch A; code=$?
check "branch opens a zoomed Hunk pane next to the active pane" "0
pane-cwd A
tab-split A /cwd --focus --run exec '$script' pane 'A' 'branch'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
MOCK_PANE=P MOCK_PARENT=parent "$script" pane A branch </dev/null
check "pane starts the diff at the parent and removes its state" "pane-current
hunk diff $parent --watch
gone" "$(cat "$MOCK_LOG")
$([ -e "$TMPDIR/hunk-panes/P" ] && echo there || echo gone)"

: >"$MOCK_LOG"
MOCK_PANE=P MOCK_PARENT=parent "$script" pane A stack </dev/null
check "pane in stack mode starts the diff at the trunk" "hunk diff $main --watch" \
  "$(grep '^hunk' "$MOCK_LOG")"

: >"$MOCK_LOG"
MOCK_PANE=P "$script" pane A branch </dev/null
check "pane with no parent shows only the uncommitted changes" "hunk diff $head --watch" \
  "$(grep '^hunk' "$MOCK_LOG")"

hunk_pane P A "$parent"
: >"$MOCK_LOG"
MOCK_PARENT=parent "$script" branch A
check "branch from the agent of an open pane zooms the pane" "pane-zoom P on" "$(cat "$MOCK_LOG")"

: >"$MOCK_LOG"
MOCK_PARENT=parent "$script" stack P
check "stack from an open branch pane gives the same session the trunk as its base" \
  "hunk session reload S1 --source $repo -- diff $main
pane-zoom P on
$main" "$(cat "$MOCK_LOG" "$TMPDIR/hunk-panes/P/base")"

hunk_pane P A "$parent"
export MOCK_COMMENTS='{"comments":[
  {"noteId":"user:1","filePath":"a.kt","newRange":[3,3],"body":"Rename"},
  {"noteId":"user:2","parentId":"mcp:9","filePath":"b.kt","oldRange":[4,6],"body":"Why?"}]}'
: >"$MOCK_LOG"
"$script" send P; code=$?
check "send gives the comments to the agent and unzooms the pane" "0
agent-prompt A
pane-zoom P off" "$code
$(cat "$MOCK_LOG")"
check "send tells the agent the session, and the place and id of each comment" \
  "\`hunk session comment add S1 --reply-to <id> --author <your name> --summary <reply>\`

1. \`a.kt:3\` (id \`user:1\`) - Rename
2. \`b.kt:4-6 (old side)\` (id \`user:2\`, a reply to \`mcp:9\`) - Why?" "$(tail -n 4 "$MOCK_PROMPT")"

: >"$MOCK_LOG"
"$script" send A
check "a second send with no new comments only unzooms the pane" "pane-zoom P off" \
  "$(cat "$MOCK_LOG")"

export MOCK_COMMENTS='{"comments":[
  {"noteId":"user:1","filePath":"a.kt","newRange":[3,3],"body":"Rename to size"},
  {"noteId":"user:2","filePath":"b.kt","newRange":[4,4],"body":"Why?"}]}'
: >"$MOCK_LOG"
err=$(MOCK_PROMPT_FAIL="agent is blocked" "$script" send P 2>&1); code=$?
check "a failed send shows the error and keeps the pane zoomed" \
  "1 Hunk comments not sent: agent is blocked
notify Hunk comments not sent agent is blocked" "$code $err
$(cat "$MOCK_LOG")"

"$script" send P
check "after a failed send, the next send has only the edited comment" \
  "1. \`a.kt:3\` (id \`user:1\`) - Rename to size" "$(tail -n 1 "$MOCK_PROMPT")"

err=$(MOCK_NO_SESSION=1 "$script" send P 2>&1); code=$?
check "send with no Hunk session shows an error" \
  "1 Hunk comments not sent: Hunk has no session. The diff can be too large." "$code $err"

: >"$MOCK_LOG"
"$script" file A /abs/a.kt 42; code=$?
check "file opens a zoomed pane for the file next to the active pane" "0
pane-cwd A
tab-split A /cwd --focus --run exec '$script' file-pane 'A' '/abs/a.kt' '42'
pane-zoom S on" "$code
$(cat "$MOCK_LOG")"

mkdir -p "$repo/src"
printf 'one\n\n  two' >"$repo/src/a b.kt"
MOCK_PANE=F "$script" file-pane A "$repo/src/a b.kt" '' </dev/null; code=$?
check "file-pane shows the full file as added lines" "0
diff --git a/src/a b.kt b/src/a b.kt
new file mode 100644
--- /dev/null
+++ b/src/a b.kt	
@@ -0,0 +1,3 @@
+one
+
+  two" "$code
$(cat "$MOCK_PATCH")"

err=$(MOCK_PANE=F "$script" file-pane A "$repo/missing.kt" '' </dev/null 2>&1); code=$?
check "file-pane with no file shows an error" "1 $repo/missing.kt is empty or does not exist" \
  "$code $(head -n 1 <<<"$err")"

hunk_pane F A "$parent"
printf '%s\n' /abs/a.kt >"$TMPDIR/hunk-panes/F/file"
"$script" send F
check "send from a file pane asks about the code" \
  "I have the following comments and questions about the code." "$(head -n 1 "$MOCK_PROMPT")"

for pane in A F; do
  : >"$MOCK_LOG"
  "$script" branch "$pane"
  check "branch from $pane, with only a file pane open, opens a branch pane for the agent" \
    "tab-split A /cwd --focus --run exec '$script' pane 'A' 'branch'" \
    "$(grep '^tab-split' "$MOCK_LOG")"
done

exit $fail
