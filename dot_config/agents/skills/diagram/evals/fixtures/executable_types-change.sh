#!/usr/bin/env bash
# Usage: types-change.sh <repo-dir>
# Branch `feat/export-formats` vs `main`. Only types change, no build file:
#   DocumentWriter          new interface in :core:export
#   PdfDocumentWriter       new, implements it
#   MarkdownDocumentWriter  new, implements it
#   PdfWriter               removed from :core:export
#   ExportUseCase           (:feature:reader) calls DocumentWriter, not PdfWriter
# Neighbor that stays: ReaderViewModel calls ExportUseCase.
# Not in the diagram: BookmarkStore, ReaderTheme, ExportLog.
source "$(dirname "$0")/../../../../evals/fixture-lib.sh"
source "$(dirname "$0")/gradle-lib.sh"
init_repo "$1"

settings :feature:reader :core:export
module :feature:reader implementation=:core:export
module :core:export

put core/export/src/main/kotlin/app/export/PdfWriter.kt <<'EOF'
package app.export

class PdfWriter {
    fun write(title: String, text: String): ByteArray = "%PDF $title $text".toByteArray()
}
EOF
put core/export/src/main/kotlin/app/export/ExportLog.kt <<'EOF'
package app.export

class ExportLog {
    val lines = mutableListOf<String>()
}
EOF
put feature/reader/src/main/kotlin/app/reader/ExportUseCase.kt <<'EOF'
package app.reader

import app.export.PdfWriter

class ExportUseCase(private val writer: PdfWriter) {
    fun export(title: String, text: String): ByteArray = writer.write(title, text)
}
EOF
put feature/reader/src/main/kotlin/app/reader/ReaderViewModel.kt <<'EOF'
package app.reader

class ReaderViewModel(private val exportUseCase: ExportUseCase, private val bookmarks: BookmarkStore) {
    fun onExportTapped(title: String, text: String): Int = exportUseCase.export(title, text).size
    fun onBookmarkTapped(page: Int) = bookmarks.add(page)
}
EOF
put feature/reader/src/main/kotlin/app/reader/BookmarkStore.kt <<'EOF'
package app.reader

class BookmarkStore {
    private val pages = mutableSetOf<Int>()
    fun add(page: Int) = pages.add(page)
}
EOF
put feature/reader/src/main/kotlin/app/reader/ReaderTheme.kt <<'EOF'
package app.reader

enum class ReaderTheme { LIGHT, DARK, SEPIA }
EOF
commit "Reader"
add_origin

git switch -q -c feat/export-formats
git rm -q core/export/src/main/kotlin/app/export/PdfWriter.kt
put core/export/src/main/kotlin/app/export/DocumentWriter.kt <<'EOF'
package app.export

interface DocumentWriter {
    fun write(title: String, text: String): ByteArray
}
EOF
put core/export/src/main/kotlin/app/export/PdfDocumentWriter.kt <<'EOF'
package app.export

class PdfDocumentWriter : DocumentWriter {
    override fun write(title: String, text: String) = "%PDF $title $text".toByteArray()
}
EOF
put core/export/src/main/kotlin/app/export/MarkdownDocumentWriter.kt <<'EOF'
package app.export

class MarkdownDocumentWriter : DocumentWriter {
    override fun write(title: String, text: String) = "# $title\n\n$text\n".toByteArray()
}
EOF
put feature/reader/src/main/kotlin/app/reader/ExportUseCase.kt <<'EOF'
package app.reader

import app.export.DocumentWriter

class ExportUseCase(private val writer: DocumentWriter) {
    fun export(title: String, text: String): ByteArray = writer.write(title, text)
}
EOF
commit "Export documents in more than one format"
