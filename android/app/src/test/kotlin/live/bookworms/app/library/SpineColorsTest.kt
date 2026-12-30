package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.SpineAnswer
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.SpinePalette
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SpineColorsTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val red = SpinePalette("#440000", "#ffffff", "#ffffff")
    private val blue = SpinePalette("#000044", "#ffffff", "#ffffff")
    private val service = FakeBackend()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val books = MutableStateFlow<List<ShelfRow>?>(listOf(row("Dune", cover = A), row("Emma", cover = B), row("Persuasion")))

    private fun colors() = main.kept(SpineColors(service, books, copies, ME))
    private val asks get() = service.asked.count { it == "spineColors" }

    @Test fun `asks until every cover was read, a second apart`() {
        service.spines += listOf(SpineAnswer(mapOf(A to red), 24), SpineAnswer(mapOf(A to red, B to blue), 0))
        val colors = colors().apply { find() }
        assertEquals("the first ones show already", mapOf(A to red), colors.palettes.value)
        colors.find()
        main.after(1_000)
        assertEquals(mapOf(A to red, B to blue), colors.palettes.value)
        assertEquals("one search at a time", 2, asks)
        colors.find()
        main.after(5_000)
        assertEquals("all are known", 2, asks)
    }

    @Test fun `last time's show before anything answers, of the books you still have`() {
        service.spines += SpineAnswer(mapOf(A to red, B to blue), 0)
        colors().find()
        books.value = books.value!!.drop(1)
        books.value = books.value!! + row("New", cover = C)
        service.spines += SpineAnswer(mapOf(B to blue), 0)
        colors().find()
        service.before = { CompletableDeferred<Unit>().await() }
        assertEquals(mapOf(B to blue), colors().palettes.value)
    }

    @Test fun `a cover nobody can read isn't asked for again until your books change`() {
        service.spines += SpineAnswer(mapOf(A to red), 0)
        val colors = colors().apply { find() }
        colors.find()
        assertEquals(1, asks)
        books.value = books.value!! + row("New", cover = C)
        service.spines += SpineAnswer(mapOf(A to red, C to blue), 0)
        colors.find()
        assertEquals(2, asks)
        assertEquals(mapOf(A to red, C to blue), colors.palettes.value)
    }

    @Test fun `a book added while they're asked for gets its colors too`() {
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        val colors = colors().apply { find() }
        books.value = books.value!! + row("New", cover = C)
        colors.find()
        service.spines += listOf(SpineAnswer(mapOf(A to red), 0), SpineAnswer(mapOf(A to red, C to blue), 0))
        answered.complete(Unit)
        main.after(1_000)
        assertEquals(mapOf(A to red, C to blue), colors.palettes.value)
        main.after(60_000)
        colors.find()
        assertEquals("nobody can read the third", 2, asks)
    }

    @Test fun `what can't be asked is asked the next time`() {
        val colors = colors()
        service.before = { throw BackendError(null, "", "") }
        colors.find()
        service.before = {}
        service.spines += SpineAnswer(mapOf(A to red), 0)
        colors.find()
        assertEquals(mapOf(A to red), colors.palettes.value)
    }

    @Test fun `it stops when nothing new comes`() {
        repeat(9) { service.spines += SpineAnswer(emptyMap(), 24) }
        colors().find()
        main.after(60_000)
        assertEquals(1, asks)
    }

    @Test fun `without covers nothing is asked`() {
        books.value = listOf(row("Persuasion"), row("Old", cover = "http://insecure/a.jpg"))
        colors().find()
        assertEquals(0, asks)
    }

    private companion object {
        const val A = "https://covers.example/a.jpg"
        const val B = "https://covers.example/b.jpg"
        const val C = "https://covers.example/c.jpg"
    }
}
