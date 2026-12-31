# Gradle helpers for the fixtures. Source it after fixture-lib.sh.

# settings <module...> - writes settings.gradle.kts.
settings() {
  { echo 'rootProject.name = "app"'; printf 'include("%s")\n' "$@"; } | put settings.gradle.kts
}

# module <path> <dependency...> - writes the build file. A dependency is <scope>=<module path>.
module() {
  local dir="${1#:}"; shift
  {
    printf 'plugins {\n    kotlin("jvm")\n}\n\ndependencies {\n'
    for d in "$@"; do printf '    %s(project("%s"))\n' "${d%%=*}" "${d#*=}"; done
    printf '}\n'
  } | put "${dir//://}/build.gradle.kts"
}
