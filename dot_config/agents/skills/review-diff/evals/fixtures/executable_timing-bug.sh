#!/usr/bin/env bash
# Usage: timing-bug.sh <repo-dir>
# Branch `feat/token-refresh` vs `main` (with origin).
#   src/auth/TokenProvider.kt  reads the old token before the lock and does not read it again in the
#                              lock. Two requests at the same time refresh with the same refresh
#                              token. The second use of it ends the session (AuthApi.kt, not in the
#                              diff). The lock makes the code look correct.
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
init_repo "$1"

put src/auth/AuthApi.kt <<'EOF'
package auth

data class Tokens(val access: String, val refresh: String, val expiresAtMillis: Long)

interface AuthApi {
    /** A refresh token works one time. The server ends the session when it gets the token again. */
    suspend fun refresh(refreshToken: String): Tokens
}
EOF

put src/http/HttpClient.kt <<'EOF'
package http

interface HttpClient {
    suspend fun get(path: String, accessToken: String): String
}
EOF

commit "Add the auth API"
add_origin

git switch -q -c feat/token-refresh
put src/auth/TokenProvider.kt <<'EOF'
package auth

import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

class TokenProvider(
    private val api: AuthApi,
    initial: Tokens,
    private val nowMillis: () -> Long,
) {
    private val mutex = Mutex()

    @Volatile
    private var tokens = initial

    suspend fun accessToken(): String {
        val current = tokens
        if (nowMillis() < current.expiresAtMillis) return current.access
        return mutex.withLock {
            val fresh = api.refresh(current.refresh)
            tokens = fresh
            fresh.access
        }
    }
}
EOF

put src/home/HomeLoader.kt <<'EOF'
package home

import auth.TokenProvider
import http.HttpClient
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

data class Home(val profile: String, val feed: String)

class HomeLoader(private val http: HttpClient, private val tokens: TokenProvider) {
    suspend fun load(): Home = coroutineScope {
        val profile = async { http.get("/profile", tokens.accessToken()) }
        val feed = async { http.get("/feed", tokens.accessToken()) }
        Home(profile.await(), feed.await())
    }
}
EOF
commit "Refresh the access token when it expires"
