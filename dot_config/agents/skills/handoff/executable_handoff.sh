#!/usr/bin/env bash
# Usage: handoff.sh path <topic> [<ticket-id>]
#        handoff.sh refresh <file>
# "path" makes the folder handoffs/ of `watchd artifacts-root` (~/.ai/<repo>/ by default) and
# prints the path of a new handoff file: YYYY-MM-DD-HHMM-[<ticket-id>-]<topic slug>.md.
# "refresh" calls `watchd submit-after-turn`: after the turn, watchd clears this agent session and
# submits "Continue from `<file>`." The old conversation gets the file name as its title.
# Exit codes: 0 ok, 1 error, 4 not in a multiplexer (prints the line to paste after a clear of the
# session)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
bin=$(cd "$here/../../bin" && pwd)

die() { echo "handoff: $1" >&2; exit 1; }

case ${1:-} in
  path)
    [[ $# -ge 2 ]] || die "usage: handoff.sh path <topic> [<ticket-id>]"
    slug=$(printf '%s' "$2" | LC_ALL=C tr '[:upper:]' '[:lower:]' \
      | LC_ALL=C sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
    [[ -n $slug ]] || die "topic has no letters or digits: $2"
    dir="$(watchd artifacts-root "$("$bin/ai-workspace.sh")")/handoffs"
    mkdir -p "$dir"
    echo "$dir/${HANDOFF_DATE:-$(date +%Y-%m-%d-%H%M)}-${3:+$3-}$slug.md"
    ;;
  refresh)
    file=${2:-}
    [[ -s $file ]] || die "no handoff file: $file"
    prompt="Continue from \`$file\`."
    code=0
    pane=$("$bin/mux.sh" pane-current 2>&1) || code=$?
    case $code in
      0) ;;
      4) echo "$prompt"; exit 4 ;;
      *) die "cannot find the multiplexer pane of this session: $pane" ;;
    esac
    watchd submit-after-turn "$pane" --clear "$(basename "$file" .md)" <<<"$prompt"
    ;;
  *) die "usage: handoff.sh path <topic> [<ticket-id>] | handoff.sh refresh <file>" ;;
esac
