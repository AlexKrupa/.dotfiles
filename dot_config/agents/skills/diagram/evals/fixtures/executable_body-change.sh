#!/usr/bin/env bash
# Usage: body-change.sh <repo-dir>
# Branch `fix/rounding` vs `main`. Only the body of PriceFormatter.format changes.
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
init_repo "$1"

put src/main/kotlin/shop/PriceFormatter.kt <<'EOF'
package shop

class PriceFormatter {
    fun format(cents: Long): String = "${cents / 100}.${cents % 100}"
}
EOF
put src/main/kotlin/shop/CartViewModel.kt <<'EOF'
package shop

class CartViewModel(private val formatter: PriceFormatter) {
    fun total(cents: List<Long>): String = formatter.format(cents.sum())
}
EOF
commit "Cart"
add_origin

git switch -q -c fix/rounding
put src/main/kotlin/shop/PriceFormatter.kt <<'EOF'
package shop

class PriceFormatter {
    fun format(cents: Long): String = "${cents / 100}.${(cents % 100).toString().padStart(2, '0')}"
}
EOF
commit "Show prices with two decimals"
