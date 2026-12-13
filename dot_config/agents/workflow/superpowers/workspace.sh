# shellcheck shell=bash
# Sourced by open-findings.sh and progress.sh.

# plan_workspace <plan-path> <repo-root>: prints the Superpowers workspace of the plan
# (.superpowers/sdd/<dir>/ with a plan-path marker that names the plan), or nothing.
plan_workspace() {
  local plan=$1 root=$2 plan_dir plan_abs plan_id marker
  # The same plan id as superpowers sdd-workspace: repo-relative in the repo, else absolute.
  plan_dir=$(cd "$(dirname "$plan")" && pwd -P)
  plan_abs="$plan_dir/$(basename "$plan")"
  case $plan_abs in
    "$root"/*) plan_id=${plan_abs#"$root"/} ;;
    *) plan_id=$plan_abs ;;
  esac
  for marker in "$root"/.superpowers/sdd/*/plan-path; do
    [[ -f $marker && $(cat "$marker") == "$plan_id" ]] || continue
    dirname "$marker"
    return
  done
}
