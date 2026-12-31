#!/usr/bin/env bash
# Usage: large-change.sh <repo-dir>
# Branch `feat/offline` vs `main`. A different type change in each of 4 units, 20 types together, no
# build file. <caller> calls <changed>, which calls <new 1> and <new 2>, not the removed <old>:
#   unit              caller             changed            old             new 1             new 2
#   :feature:cart     CartViewModel      CartRepository     CartClient      CartRemoteSource  CartDatabase
#   :feature:orders   OrdersPresenter    OrderSubmitter     OrderApi        OrderQueue        OrderUploader
#   :feature:profile  ProfileScreen      AvatarLoader       ImageDownloader AvatarDiskCache   AvatarDecoder
#   :feature:search   SearchController   SearchEngine       RemoteSearch    LocalIndex        QueryParser
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
source "$(dirname "$0")/gradle-lib.sh"
init_repo "$1"

units='cart CartViewModel CartRepository CartClient CartRemoteSource CartDatabase
orders OrdersPresenter OrderSubmitter OrderApi OrderQueue OrderUploader
profile ProfileScreen AvatarLoader ImageDownloader AvatarDiskCache AvatarDecoder
search SearchController SearchEngine RemoteSearch LocalIndex QueryParser'

# kotlin_class <unit> <name> <body> <dependency...> - writes a class that gets its dependencies in the
# constructor.
kotlin_class() {
  local unit="$1" name="$2" body="$3" parameters=""; shift 3
  for d in "$@"; do parameters+="private val ${d,}: $d, "; done
  put "feature/$unit/src/main/kotlin/app/$unit/$name.kt" <<EOF
package app.$unit

class $name(${parameters%, }) {
    fun run(input: String): String = $body
}
EOF
}

settings :feature:cart :feature:orders :feature:profile :feature:search
while read -r unit caller changed old _ _; do
  module ":feature:$unit"
  kotlin_class "$unit" "$old" '"remote $input"'
  kotlin_class "$unit" "$changed" "${old,}.run(input)" "$old"
  kotlin_class "$unit" "$caller" "${changed,}.run(input)" "$changed"
done <<<"$units"
commit "Features"
add_origin

git switch -q -c feat/offline
while read -r unit _ changed old first second; do
  git rm -q "feature/$unit/src/main/kotlin/app/$unit/$old.kt"
  kotlin_class "$unit" "$first" '"first $input"'
  kotlin_class "$unit" "$second" '"second $input"'
  kotlin_class "$unit" "$changed" "${second,}.run(${first,}.run(input))" "$first" "$second"
done <<<"$units"
commit "Make all features work offline"
