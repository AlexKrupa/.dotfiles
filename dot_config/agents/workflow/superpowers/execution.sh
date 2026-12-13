# shellcheck shell=bash
# Superpowers adapter of exec. exec.sh sources this file.

# The execution modes, separated by spaces. The mode rule is in execution.md.
# shellcheck disable=SC2034
modes="subagent native"

# execution_skill <mode>: prints the execution skill of the mode. Returns 1 for an unknown mode.
execution_skill() {
  case $1 in
    subagent) echo superpowers:subagent-driven-development ;;
    native) echo superpowers:executing-plans ;;
    *) return 1 ;;
  esac
}

# Replaces the end of the execution skill. The review session reads the plan workspace.
# shellcheck disable=SC2034
execution_end="After the last task, skip the final review and the finish of the skill, and keep the plan workspace."
