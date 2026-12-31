#!/usr/bin/env bash
# Usage: shop.sh <repo-dir>
# Existing code on `main`, with no change. Each part fits another diagram type:
#   calls       CheckoutViewModel -> PayUseCase -> StockApi, CardGateway, OrderStore, in this order
#   states      OrderStatus with `next` and the terminal states DELIVERED and CANCELLED
#   data        db/schema.sql: customers, orders, order_items, products
#   inheritance PaymentMethod with Card, Transfer, and Voucher
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
init_repo "$1"

put src/main/kotlin/shop/checkout/CheckoutViewModel.kt <<'EOF'
package shop.checkout

class CheckoutViewModel(private val payUseCase: PayUseCase) {
    var message = ""
        private set

    fun onPayTapped(order: Order, card: String) {
        message = if (payUseCase.pay(order, card)) "Paid" else "Card declined"
    }
}
EOF

put src/main/kotlin/shop/checkout/PayUseCase.kt <<'EOF'
package shop.checkout

class PayUseCase(
    private val stockApi: StockApi,
    private val cardGateway: CardGateway,
    private val orderStore: OrderStore,
) {
    fun pay(order: Order, card: String): Boolean {
        stockApi.reserve(order.id)
        val isPaid = cardGateway.charge(card, order.totalCents)
        if (isPaid) orderStore.markPaid(order.id) else stockApi.release(order.id)
        return isPaid
    }
}

interface StockApi {
    fun reserve(orderId: String)
    fun release(orderId: String)
}

interface CardGateway {
    fun charge(card: String, cents: Long): Boolean
}

interface OrderStore {
    fun markPaid(orderId: String)
}
EOF

put src/main/kotlin/shop/checkout/Order.kt <<'EOF'
package shop.checkout

data class Order(val id: String, val totalCents: Long, val status: OrderStatus = OrderStatus.CREATED)

enum class OrderStatus {
    CREATED, PAID, SHIPPED, DELIVERED, CANCELLED;

    /** The statuses that an order can get next. */
    val next: Set<OrderStatus>
        get() = when (this) {
            CREATED -> setOf(PAID, CANCELLED)
            PAID -> setOf(SHIPPED, CANCELLED)
            SHIPPED -> setOf(DELIVERED)
            DELIVERED, CANCELLED -> emptySet()
        }
}
EOF

put src/main/kotlin/shop/payment/PaymentMethod.kt <<'EOF'
package shop.payment

abstract class PaymentMethod(val id: String) {
    abstract fun feeCents(totalCents: Long): Long
    open fun label(): String = id
}

class Card(id: String, val lastDigits: String) : PaymentMethod(id) {
    override fun feeCents(totalCents: Long) = totalCents / 50
    override fun label() = "**** $lastDigits"
}

class Transfer(id: String, val iban: String) : PaymentMethod(id) {
    override fun feeCents(totalCents: Long) = 0L
}

class Voucher(id: String, val balanceCents: Long) : PaymentMethod(id) {
    override fun feeCents(totalCents: Long) = 0L
    fun covers(totalCents: Long) = balanceCents >= totalCents
}
EOF

put db/schema.sql <<'EOF'
CREATE TABLE customers (id TEXT PRIMARY KEY, email TEXT NOT NULL UNIQUE);
CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT NOT NULL, price_cents INTEGER NOT NULL);
CREATE TABLE orders (
  id TEXT PRIMARY KEY,
  customer_id TEXT NOT NULL REFERENCES customers(id),
  status TEXT NOT NULL
);
CREATE TABLE order_items (
  order_id TEXT NOT NULL REFERENCES orders(id),
  product_id TEXT NOT NULL REFERENCES products(id),
  quantity INTEGER NOT NULL,
  PRIMARY KEY (order_id, product_id)
);
EOF

commit "Shop"
add_origin
