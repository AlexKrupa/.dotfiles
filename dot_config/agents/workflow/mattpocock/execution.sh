# shellcheck shell=bash
# mattpocock adapter of exec. exec.sh sources this file.

# The execution modes, separated by spaces. The mode rule is in execution.md.
# shellcheck disable=SC2034
modes="native subagent"

# execution_skill <mode>: prints the execution skill of the mode. Returns 1 for an unknown mode.
execution_skill() {
  case $1 in
    native) echo implement ;;
    subagent) echo implement-spec ;;
    *) return 1 ;;
  esac
}

# Replaces the parts of the execution skills that do not fit this setup.
# shellcheck disable=SC2034
execution_end="Before the first task, read ~/.config/agents/workflow/mattpocock/execution.md, section \"Execution rules\", and follow it over the skill. After the last task, skip the code review and the PR steps of the skill."
