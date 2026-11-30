#!/usr/bin/env bash
# Usage: architecture.sh <repo-dir>
# Branch `feat/ktor-api` vs `main` (with origin). Gradle, no docs.
# High-impact changes:
#   core/api                 new module with Ktor as a second HTTP client, used by 3 feature modules.
#                            Alternative: the OkHttp client in core/network/.../HttpClient.kt.
# Changes that must not be high-impact:
#   feature/profile          adds kotlinx-datetime to one module only
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
init_repo "$1"

put settings.gradle.kts <<'EOF'
rootProject.name = "shop"
include(":feature:checkout", ":feature:orders", ":feature:search", ":feature:profile")
include(":core:network")
EOF

# module <path> <deps...> - writes <path>/build.gradle.kts. A dep with `:` at the start is a
# project, the rest are external coordinates.
module() {
  local path="$1"; shift
  local dir="${path#:}"; dir="${dir//://}"
  {
    printf 'plugins {\n    kotlin("jvm")\n}\n\ndependencies {\n'
    for d in "$@"; do
      case "$d" in
        :*) printf '    implementation(project("%s"))\n' "$d" ;;
        *) printf '    implementation("%s")\n' "$d" ;;
      esac
    done
    printf '}\n'
  } | put "$dir/build.gradle.kts"
}

module :core:network com.squareup.okhttp3:okhttp:4.12.0
module :feature:checkout :core:network
module :feature:orders :core:network
module :feature:search :core:network
module :feature:profile :core:network

put core/network/src/main/kotlin/shop/network/HttpClient.kt <<'EOF'
package shop.network

import okhttp3.OkHttpClient
import okhttp3.Request

class HttpClient(private val baseUrl: String, private val client: OkHttpClient = OkHttpClient()) {
    fun get(path: String): String =
        client.newCall(Request.Builder().url("$baseUrl$path").build()).execute().use { it.body!!.string() }
}
EOF

# feature <module> <package> <Class> <path>
feature() {
  put "feature/$1/src/main/kotlin/shop/$2/$3.kt" <<EOF
package shop.$2

import shop.network.HttpClient

class $3(private val http: HttpClient) {
    fun load(): String = http.get("$4")
}
EOF
}

feature checkout checkout CheckoutService /cart
feature orders orders OrderService /orders
feature search search SearchService /search
feature profile profile ProfileService /me

commit "Initial shop modules"
add_origin

git switch -q -c feat/ktor-api

sed -i '' 's/include(":core:network")/include(":core:network", ":core:api")/' settings.gradle.kts
module :core:api io.ktor:ktor-client-core:3.0.1 io.ktor:ktor-client-cio:3.0.1
module :feature:checkout :core:api
module :feature:orders :core:api
module :feature:search :core:api
module :feature:profile :core:network org.jetbrains.kotlinx:kotlinx-datetime:0.6.1

put core/api/src/main/kotlin/shop/api/ApiClient.kt <<'EOF'
package shop.api

import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import kotlinx.coroutines.runBlocking

class ApiClient(private val baseUrl: String, private val client: HttpClient = HttpClient(CIO)) {
    fun get(path: String): String = runBlocking { client.get("$baseUrl$path").bodyAsText() }
}
EOF

# feature_api <module> <package> <Class> <path>
feature_api() {
  put "feature/$1/src/main/kotlin/shop/$2/$3.kt" <<EOF
package shop.$2

import shop.api.ApiClient

class $3(private val api: ApiClient) {
    fun load(): String = api.get("$4")
}
EOF
}

feature_api checkout checkout CheckoutService /cart
feature_api orders orders OrderService /orders
feature_api search search SearchService /search

put feature/profile/src/main/kotlin/shop/profile/MemberSince.kt <<'EOF'
package shop.profile

import kotlinx.datetime.Instant

fun memberSince(epochSeconds: Long): String = Instant.fromEpochSeconds(epochSeconds).toString()
EOF

commit "Move checkout, orders, and search to a Ktor API client"
