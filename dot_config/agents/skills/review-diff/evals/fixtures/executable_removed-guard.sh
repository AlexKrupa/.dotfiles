#!/usr/bin/env bash
# Usage: removed-guard.sh <repo-dir>
# Branch `refactor/refund-rules` vs `main` (with origin). The commit moves the checks of
# RefundService into RefundRules and says that the behavior stays the same.
#   src/refund/RefundRules.kt  has 3 of the 4 old checks. The check for an open dispute is gone, so
#                              an order with an open dispute gets a refund, and the bank can pay the
#                              customer a second time. Only the deleted lines show it.
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
init_repo "$1"

put src/order/Order.kt <<'EOF'
package order

data class Order(
    val id: String,
    val paidCents: Long,
    val refundedCents: Long,
    val isSettled: Boolean,
    /** The customer asked the bank to take the money back. The bank decides who gets it. */
    val hasOpenDispute: Boolean,
)
EOF

put src/refund/PaymentGateway.kt <<'EOF'
package refund

interface PaymentGateway {
    fun refund(orderId: String, amountCents: Long)
}
EOF

put src/refund/RefundService.kt <<'EOF'
package refund

import order.Order

class RefundService(private val gateway: PaymentGateway) {
    fun refund(order: Order, amountCents: Long): RefundResult {
        if (amountCents <= 0) {
            return RefundResult.Rejected("The amount must be positive")
        }
        if (!order.isSettled) {
            return RefundResult.Rejected("The payment is not settled")
        }
        if (order.hasOpenDispute) {
            return RefundResult.Rejected("The order has an open dispute")
        }
        if (order.refundedCents + amountCents > order.paidCents) {
            return RefundResult.Rejected("The amount is more than the rest of the payment")
        }
        gateway.refund(order.id, amountCents)
        return RefundResult.Done
    }
}

sealed interface RefundResult {
    data object Done : RefundResult
    data class Rejected(val reason: String) : RefundResult
}
EOF

commit "Add refunds"
add_origin

git switch -q -c refactor/refund-rules
put src/refund/RefundRules.kt <<'EOF'
package refund

import order.Order

internal object RefundRules {
    /** Returns the reason to reject the refund, or null when it is allowed. */
    fun rejection(order: Order, amountCents: Long): String? {
        val remainingCents = order.paidCents - order.refundedCents
        return when {
            amountCents <= 0 -> "The amount must be positive"
            !order.isSettled -> "The payment is not settled"
            amountCents > remainingCents -> "The amount is more than the rest of the payment"
            else -> null
        }
    }
}
EOF

put src/refund/RefundService.kt <<'EOF'
package refund

import order.Order

class RefundService(private val gateway: PaymentGateway) {
    fun refund(order: Order, amountCents: Long): RefundResult {
        RefundRules.rejection(order, amountCents)?.let { return RefundResult.Rejected(it) }
        gateway.refund(order.id, amountCents)
        return RefundResult.Done
    }

    fun canRefund(order: Order, amountCents: Long): Boolean =
        RefundRules.rejection(order, amountCents) == null
}

sealed interface RefundResult {
    data object Done : RefundResult
    data class Rejected(val reason: String) : RefundResult
}
EOF

put src/refund/RefundButton.kt <<'EOF'
package refund

import order.Order

class RefundButton(private val service: RefundService) {
    fun isEnabled(order: Order): Boolean =
        service.canRefund(order, order.paidCents - order.refundedCents)
}
EOF
commit "Move the refund checks to RefundRules

The refund button needs the same checks. The behavior of refund() stays the same."
