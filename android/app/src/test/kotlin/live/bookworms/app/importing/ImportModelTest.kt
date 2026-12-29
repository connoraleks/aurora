package live.bookworms.app.importing

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.getValue
import io.github.jan.supabase.postgrest.from
import java.io.File
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ImportCheck
import live.bookworms.app.data.ImportCount
import live.bookworms.app.data.ImportRecord
import live.bookworms.app.data.ImportSource
import live.bookworms.app.data.Imports
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadExport
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.heard
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ImportModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private fun book(n: Int, status: String = "finished") = JsonObject(mapOf("title" to JsonPrimitive("Book $n"), "status" to JsonPrimitive(status)))
    private fun of(rows: List<JsonObject>) = ReadExport(ImportSource.StoryGraph, ReadExport.Summary(rows.size, rows.size, 0, rows.count { it["status"] == JsonPrimitive("want_to_read") }, 0, 2, 1), 3, rows)
    private val service = FakeBackend().apply {
        books = listOf(row("Circe", id = "c1"))
        export = of((1..45).map { book(it, if (it > 41) "want_to_read" else "finished") })
    }
    private val notes = Notes()
    private val shelf by lazy { main.kept(ShelfModel(service, SavedCopies(File(folder.root, "copies")), ME) { 0L }) }
    private val model by lazy { main.kept(ImportModel(service, shelf, notes, pause = 0L)) }
    private val now get() = model.state.value
    private val file: suspend () -> ByteArray? = { ByteArray(12) }

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(2_000) { while (!what()) delay(5) } }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun ready() {
        model.read("mine.csv", file)
        until { now.stage is ImportStage.Ready }
    }
    private val offline = BackendError(null, "offline", "")

    @Test fun `a file is read, and says where it came from`() {
        assertEquals(ImportSource.Goodreads, now.from)
        ready()
        assertEquals("readExport mine.csv 12", asked("readExport").single())
        assertEquals(ImportSource.StoryGraph, now.from)
        assertEquals("mine.csv", (now.stage as ImportStage.Ready).fileName)
        assertTrue(now.wantToRead && now.reviews)
    }

    @Test fun `a file that's no export is refused in the website's words`() {
        service.export = null
        model.read("cat.png", file)
        until { now.wrong != null }
        assertEquals("That doesn't look like an export.", now.wrong)
        assertEquals(ImportStage.Pick, now.stage)
    }

    @Test fun `one too big never leaves the phone`() {
        model.read("big.zip") { ByteArray(ImportModel.MOST + 1) }
        until { now.wrong != null }
        assertEquals("That file is too big to import from the phone. Import it on bookworms.live instead.", now.wrong)
        assertTrue(asked("readExport").isEmpty())
    }

    @Test fun `one the phone can't open, and one that can't be sent`() {
        model.read("gone.csv") { null }
        until { now.wrong != null }
        assertEquals("Couldn't read that file. Choose the file Goodreads, StoryGraph, Hardcover or Amazon gave you.", now.wrong)
        service.before = { throw offline }
        model.read("mine.csv", file)
        until { asked("readExport").isNotEmpty() && now.stage == ImportStage.Pick }
        assertEquals("Couldn't reach Book Worms. Check your connection and try again.", now.wrong)
    }

    @Test fun `twenty books at a time, and your library has them at the end`() {
        ready()
        service.counted = { ImportCount(added = it.size - 1, merged = 1) }
        model.start()
        until { now.stage is ImportStage.Done }
        assertEquals(listOf("startImport storygraph mine.csv 45"), asked("startImport"))
        assertEquals(listOf(20, 20, 5).map { "importRows import-1 $it true true" }, asked("importRows"))
        assertEquals(ImportCount(added = 42, merged = 3), (now.stage as ImportStage.Done).count)
        until { asked("refreshCovers").isNotEmpty() }
        assertTrue(service.asked.indexOf("finishImport import-1") < service.asked.indexOf("refreshCovers"))
        assertEquals("import-1", now.overview.imports.single().id)
    }

    @Test fun `without the books you only want to read, or your reviews`() {
        ready()
        model.wantToRead(false)
        model.reviews(false)
        model.start()
        until { now.stage is ImportStage.Done }
        assertEquals(listOf("startImport storygraph mine.csv 41"), asked("startImport"))
        assertEquals(listOf(20, 20, 1).map { "importRows import-1 $it false false" }, asked("importRows"))
    }

    @Test fun `an import that doesn't start leaves the file ready`() {
        ready()
        service.before = { if (it.startsWith("startImport")) throw BackendError(500, "", "") }
        model.start()
        until { now.wrong != null }
        assertEquals("Couldn't start the import. Try again.", now.wrong)
        assertTrue(now.stage is ImportStage.Ready)
    }

    @Test fun `a batch that fails once is sent again`() {
        ready()
        var times = 0
        service.before = { if (it.startsWith("importRows") && ++times == 2) throw offline }
        model.start()
        until { now.stage is ImportStage.Done }
        assertEquals(ImportCount(added = 45), (now.stage as ImportStage.Done).count)
    }

    @Test fun `books the website can't save are counted, and the rest goes on`() {
        ready()
        var times = 0
        service.before = { if (it.startsWith("importRows") && ++times in 2..3) throw BackendError(500, "", "") }
        model.start()
        until { now.stage is ImportStage.Done }
        assertEquals(ImportCount(added = 25, failed = 20), (now.stage as ImportStage.Done).count)
    }

    @Test fun `without a connection it stops where it is, and goes on from there`() {
        ready()
        var there = true
        var times = 0
        service.before = { if (it.startsWith("importRows") && (++times > 1 && !there || times == 2)) { there = false; throw offline } }
        model.start()
        until { now.stage is ImportStage.Stopped }
        assertEquals(ImportStage.Stopped(20, 45, ImportCount(added = 20)), now.stage)
        assertTrue(asked("finishImport").isEmpty())
        service.before = {}
        service.asked.clear()
        model.goOn()
        until { now.stage is ImportStage.Done }
        assertEquals(listOf(20, 5).map { "importRows import-1 $it true true" }, asked("importRows"))
        assertEquals(ImportCount(added = 45), (now.stage as ImportStage.Done).count)
        assertTrue(asked("startImport").isEmpty())
    }

    @Test fun `or it ends there, and what's in stays`() {
        ready()
        var times = 0
        service.before = { if (it.startsWith("importRows") && ++times > 1) throw offline }
        model.start()
        until { now.stage is ImportStage.Stopped }
        service.before = {}
        model.end()
        until { now.stage is ImportStage.Done }
        assertEquals(ImportCount(added = 20), (now.stage as ImportStage.Done).count)
        assertEquals(1, asked("finishImport").size)
    }

    @Test fun `a second tap starts nothing`() {
        ready()
        model.start()
        model.start()
        until { now.stage is ImportStage.Done }
        assertEquals(1, asked("startImport").size)
    }

    @Test fun `it's said that it's done when you're looking elsewhere`() {
        ready()
        model.watched(true)
        model.start()
        until { now.stage is ImportStage.Done }
        assertNull(notes.now.value)
        model.again()
        ready()
        model.watched(false)
        model.start()
        until { notes.now.value != null }
        assertEquals("Import finished. 45 new books added.", notes.now.value?.text)
    }

    @Test fun `an import is taken back`() {
        service.imports = Imports(listOf(ImportRecord("i9", "goodreads", added = 4, createdAt = "2026-12-20T10:00:00Z")))
        runBlocking { model.look() }
        model.undo("i9")
        until { now.overview.imports.single().undoneAt != null }
        assertEquals(1, asked("undoImport").size)
        assertNull(now.wrong)
    }

    @Test fun `one that wasn't taken back says so, and one whose answer got lost is looked up`() {
        service.imports = Imports(listOf(ImportRecord("i9", "goodreads", added = 4, createdAt = "2026-12-20T10:00:00Z")))
        runBlocking { model.look() }
        service.before = { if (it.startsWith("undoImport")) throw BackendError(500, "", "") }
        model.undo("i9")
        until { now.wrong != null }
        assertTrue(now.wrong!!.startsWith("Couldn't undo that import."))
        model.heard()
        service.before = {}
        service.after = { if (it.startsWith("undoImport")) throw offline }
        until { now.undoing == null }
        model.undo("i9")
        until { now.overview.imports.single().undoneAt != null && now.undoing == null }
        assertNull(now.wrong)
    }

    @Test fun `a match is kept, or your own details are used`() {
        fun check(id: String) = ImportCheck(id, ImportCheck.Original("Emma: a novel"), ImportCheck.Book("b$id", "Emma"))
        service.imports = Imports(checks = listOf(check("1"), check("2")))
        runBlocking { model.look() }
        model.resolve("1", keep = true)
        until { now.overview.checks.size == 1 }
        until { now.checking == null }
        model.resolve("2", keep = false)
        until { now.overview.checks.isEmpty() }
        assertEquals(listOf("resolveCheck 1 true", "resolveCheck 2 false"), asked("resolveCheck"))
    }

    @Test fun `what it says at the end`() {
        assertEquals("1 new book added.", ImportWords.done(ImportCount(added = 1)))
        assertEquals("0 new books added, 1 you already had was filled in.", ImportWords.done(ImportCount(merged = 1)))
        assertEquals(
            "1,204 new books added, 3 you already had were filled in. 2 matched by title. Check them above. 1 couldn't be saved; import the file again to retry it.",
            ImportWords.done(ImportCount(1_204, 3, 2, 1)),
        )
    }
}
