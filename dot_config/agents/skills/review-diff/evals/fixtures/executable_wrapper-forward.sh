#!/usr/bin/env bash
# Usage: wrapper-forward.sh <repo-dir>
# Branch `feat/profile-cache` vs `main` (with origin).
#   src/store/CachingStore.kt  wraps a KeyValueStore with `by delegate` and overrides get, put, and
#                              remove. removeAll(prefix) goes only to the delegate, so the cache
#                              keeps the entries. Logout.kt (not in the diff) calls removeAll, so
#                              the data of the user stays readable after a logout.
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
init_repo "$1"

put src/store/KeyValueStore.kt <<'EOF'
package store

interface KeyValueStore {
    fun get(key: String): String?
    fun put(key: String, value: String)
    fun remove(key: String)
    fun removeAll(prefix: String)
}
EOF

put src/store/DiskStore.kt <<'EOF'
package store

import java.io.File

class DiskStore(private val folder: File) : KeyValueStore {
    @Synchronized
    override fun get(key: String): String? = file(key).takeIf { it.exists() }?.readText()

    @Synchronized
    override fun put(key: String, value: String) = file(key).writeText(value)

    @Synchronized
    override fun remove(key: String) {
        file(key).delete()
    }

    @Synchronized
    override fun removeAll(prefix: String) {
        folder.listFiles().orEmpty().filter { it.name.startsWith(prefix) }.forEach { it.delete() }
    }

    private fun file(key: String) = File(folder, key)
}
EOF

put src/account/Logout.kt <<'EOF'
package account

import store.KeyValueStore

class Logout(private val store: KeyValueStore) {
    fun run() {
        store.removeAll("user.")
    }
}
EOF

put src/profile/ProfileRepo.kt <<'EOF'
package profile

import store.KeyValueStore

class ProfileRepo(private val store: KeyValueStore) {
    fun name(): String? = store.get("user.name")

    fun saveName(name: String) = store.put("user.name", name)
}
EOF

put src/App.kt <<'EOF'
import account.Logout
import java.io.File
import profile.ProfileRepo
import store.DiskStore

class App(folder: File) {
    private val store = DiskStore(folder)
    val profile = ProfileRepo(store)
    val logout = Logout(store)
}
EOF

commit "Add profile storage"
add_origin

git switch -q -c feat/profile-cache
put src/store/CachingStore.kt <<'EOF'
package store

import java.util.concurrent.ConcurrentHashMap

/** Keeps values in memory, because the profile header reads them for each frame. */
class CachingStore(private val delegate: KeyValueStore) : KeyValueStore by delegate {
    private val cache = ConcurrentHashMap<String, String>()

    @Synchronized
    override fun get(key: String): String? =
        cache[key] ?: delegate.get(key)?.also { cache[key] = it }

    @Synchronized
    override fun put(key: String, value: String) {
        delegate.put(key, value)
        cache[key] = value
    }

    @Synchronized
    override fun remove(key: String) {
        delegate.remove(key)
        cache.remove(key)
    }
}
EOF

put src/App.kt <<'EOF'
import account.Logout
import java.io.File
import profile.ProfileRepo
import store.CachingStore
import store.DiskStore

class App(folder: File) {
    private val store = CachingStore(DiskStore(folder))
    val profile = ProfileRepo(store)
    val logout = Logout(store)
}
EOF
commit "Cache the stored values in memory"
