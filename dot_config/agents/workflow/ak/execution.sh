# shellcheck shell=bash
# ak adapter of exec. exec.sh sources this file.

# One execution mode: `develop` decides itself when it uses subagents.
# shellcheck disable=SC2034
modes="default"

# execution_skill <mode>: prints the execution skill of the mode. Returns 1 for an unknown mode.
execution_skill() {
  case $1 in
    default) echo develop ;;
    *) return 1 ;;
  esac
}

# shellcheck disable=SC2034
execution_end="Before the first task, read ~/.config/agents/workflow/ak/rules.md and follow it. Finish all tasks of the plan."
