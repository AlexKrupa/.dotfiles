#!/usr/bin/env bash
# Usage: units-change.sh <repo-dir>
# Branch `feat/sync` vs `main`. Units change:
#   :core:legacy-sync  removed, with its dependency on :core:network
#   :core:sync         new, depends on :core:network
#   :feature:notes     api :core:legacy-sync -> api :core:sync
# Affected: :app (direct), :shell:phone and :shell:tablet (indirect, through :app).
# Not in the diagram: :core:database (a dependency that stays), :feature:profile.
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
source "$(dirname "$0")/gradle-lib.sh"
init_repo "$1"

settings :shell:phone :shell:tablet :app :feature:notes :feature:profile \
  :core:legacy-sync :core:network :core:database
module :shell:phone implementation=:app
module :shell:tablet implementation=:app
module :app implementation=:feature:notes implementation=:feature:profile
module :feature:notes api=:core:legacy-sync implementation=:core:database
module :feature:profile implementation=:core:database
module :core:legacy-sync implementation=:core:network
module :core:network
module :core:database

put core/network/src/main/kotlin/app/network/Http.kt <<'EOF'
package app.network

class Http {
    fun put(path: String, body: String): Boolean = path.isNotEmpty() && body.isNotEmpty()
}
EOF
put core/legacy-sync/src/main/kotlin/app/legacysync/LegacySync.kt <<'EOF'
package app.legacysync

import app.network.Http

class LegacySync(private val http: Http) {
    fun push(note: String): Boolean = http.put("/v1/notes", note)
}
EOF
put feature/notes/src/main/kotlin/app/notes/NotesService.kt <<'EOF'
package app.notes

import app.legacysync.LegacySync

class NotesService(val sync: LegacySync) {
    fun save(note: String): Boolean = sync.push(note)
}
EOF
commit "Notes app"
add_origin

git switch -q -c feat/sync
git rm -rq core/legacy-sync
settings :shell:phone :shell:tablet :app :feature:notes :feature:profile \
  :core:sync :core:network :core:database
module :core:sync implementation=:core:network
module :feature:notes api=:core:sync implementation=:core:database
put core/sync/src/main/kotlin/app/sync/NoteSync.kt <<'EOF'
package app.sync

import app.network.Http

class NoteSync(private val http: Http) {
    fun push(id: String, note: String): Boolean = http.put("/v2/notes/$id", note)
}
EOF
put feature/notes/src/main/kotlin/app/notes/NotesService.kt <<'EOF'
package app.notes

import app.sync.NoteSync

class NotesService(val sync: NoteSync) {
    fun save(id: String, note: String): Boolean = sync.push(id, note)
}
EOF
commit "Replace the legacy sync module"
