#!/usr/bin/env bash
# Usage: exec.sh [--fresh] [<mode>] <effort> <review-effort> <plan-path>
#        <mode> is one of the `modes` of the adapter. With a single mode, leave it out.
#        exec.sh review <effort> <plan-or-spec-path>
# Starts bin/after-turn.sh detached. After this agent turn, it sets the effort and submits a
# command with the absolute plan path:
# - Execution: the execution command of the adapter, with a sentence that replaces the
#   final review of the skill with the review handoff. With --fresh, it first clears the session,
#   with the plan file name as the old title.
# - Review: `/exec review <plan or spec>`. It always clears the session first.
# In a nono sandbox (NONO_CAP_FILE is set), prints the result line, then runs the helper in the
# foreground. The agent runs the script as a background task there.
# Exit codes: 0 ok, 1 error
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
bin=$here/../../bin
AFTER_TURN=${AFTER_TURN:-$bin/after-turn.sh}

die() { echo "exec: $1" >&2; exit 1; }

if [[ -z ${WORKFLOW_DIR:-} ]]; then
  adapter=$(watchd config get workflow.adapter) || die "cannot read workflow.adapter from the watchd config"
  WORKFLOW_DIR=$HOME/.config/agents/workflow/$adapter
fi
workflow=$WORKFLOW_DIR
[[ -d $workflow ]] || die "no adapter folder at $workflow"
# shellcheck source=../../workflow/superpowers/execution.sh
source "$workflow/execution.sh"

# shellcheck disable=SC2154
usage="usage: exec.sh [--fresh] [<mode>] <effort> <review-effort> <plan-path>
       <mode> is one of: $modes. With a single mode, leave it out.
       exec.sh review <effort> <plan-or-spec-path>"

check_effort() {
  case $1 in
    low | medium | high | xhigh | max) ;;
    *) die "effort must be low, medium, high, xhigh, or max, not '$1'" ;;
  esac
}

phase=execution
if [[ ${1:-} == review ]]; then
  phase=review
  [[ $# -eq 3 ]] || die "$usage"
  effort=$2 plan=$3
  check_effort "$effort"
else
  fresh=
  if [[ ${1:-} == --fresh ]]; then fresh=1; shift; fi
  read -ra mode_list <<<"$modes"
  if [[ ${#mode_list[@]} -eq 1 ]]; then
    mode=${mode_list[0]}
  else
    [[ $# -eq 4 ]] || die "$usage"
    mode=$1
    shift
    [[ " $modes " == *" $mode "* ]] || die "mode must be one of: $modes, not '$mode'"
  fi
  [[ $# -eq 3 ]] || die "$usage"
  effort=$1 review_effort=$2 plan=$3
  skill=$(execution_skill "$mode") || die "the adapter has no execution skill for mode '$mode'"
  check_effort "$effort"
  check_effort "$review_effort"
fi
code=0
pane=$("$bin/mux.sh" pane-current 2>&1) || code=$?
case $code in
  0) ;;
  4) die "this session does not run in a multiplexer pane" ;;
  *) die "cannot find the multiplexer pane of this session: $pane" ;;
esac
[[ -f $plan ]] || die "no file at $plan"
plan="$(cd "$(dirname "$plan")" && pwd)/$(basename "$plan")"
name=$(basename "$plan" .md)

if [[ $phase == review ]]; then
  label="exec review"
  clear=(--clear "$name execution")
  prompt="/exec review $plan"
else
  label=$skill
  clear=()
  [[ -z $fresh ]] || clear=(--clear "$name")
  prompt="/$skill $plan $execution_end Then read $here/SKILL.md, section \"Review handoff\", and follow it with review effort $review_effort."
fi

if [[ -n ${NONO_CAP_FILE:-} ]]; then
  # nono denies herdr calls from a detached process: its ancestry does not reach the sandbox
  # session. A background task of the agent keeps that ancestry.
  echo "$label - $effort - $plan"
  exec "$AFTER_TURN" "$pane" "${clear[@]}" "effort $effort" \
    <<<"$prompt" >>"${TMPDIR:-/tmp}/exec.log" 2>&1
fi
# Detached, so it lives after this turn. It waits until the turn ends.
nohup "$AFTER_TURN" "$pane" "${clear[@]}" "effort $effort" \
  <<<"$prompt" >>"${TMPDIR:-/tmp}/exec.log" 2>&1 &
echo "$label - $effort - $plan"
