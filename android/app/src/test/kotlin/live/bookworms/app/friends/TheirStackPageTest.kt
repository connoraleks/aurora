package live.bookworms.app.friends

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import java.time.ZoneOffset
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.TheirBookcase
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Layout
import live.bookworms.app.library.row
import live.bookworms.app.shell.TheirStackKey
import live.bookworms.rules.BookKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What somebody's page opens of their bookcase. */
class TheirStackPageTest : OnPeople() {
    private lateinit var model: PersonModel

    private fun show(key: TheirStackKey) {
        model = PersonModel(service, store, copies, ME, key.username, { ZoneOffset.UTC }) { time }
        shows { TheirStackPage(key, model, { null }, { opened += "book $it" }) { opened += "back" } }
    }

    private fun ShelfRow.on(stack: String, place: Int) = copy(stackId = stack, stackPlace = place)
    private fun ShelfRow.of(series: String, number: Double) = copy(ownSeriesName = series, ownSeriesPosition = number)
    private fun title(words: String) = page.onNode(isHeading() and hasText(words))
    private fun hides() {
        service.people = service.people.map { if (it.person.id == "ana") it.copy(seesShelf = false) else it }
    }

    @Test fun `a stack of theirs has its name and its books in their order, and a tap opens one`() {
        service.anaShows { it.copy(stacks = mapOf("s" to "Rainy days"), books = it.books.map { row -> if (row.id == "Emma") row.on("s", 2) else if (row.id == "Persuasion") row.on("s", 1) else row }) }
        show(TheirStackKey("ana_reads", stackId = "s"))
        appears("Persuasion")
        title("Rainy days").assertIsDisplayed()
        assertFalse(has(hasText("Low Tide")))
        assertTrue(page.onNode(says("Persuasion") and hasClickAction()).getUnclippedBoundsInRoot().left < page.onNode(says("Emma") and hasClickAction()).getUnclippedBoundsInRoot().left)
        page.onNode(says("Emma") and hasClickAction()).performClick()
        assertEquals(listOf("book book-Emma"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `one of a series has all of it, by number, and of the kind that showed`() {
        service.anaShows { it.copy(books = it.books + row("Dune Messiah", "want_to_read").of("Dune", 2.0) + row("Dune", "finished", finished = "2026-01-02").of("Dune", 1.0) + row("Dune, the comic", "finished").of("Dune", 3.0).let { row -> row.copy(book = row.book.copy(comicKind = "graphic_novel")) }) }
        show(TheirStackKey("ana_reads", series = "dune", kind = BookKind.Books))
        appears("Dune Messiah")
        assertTrue(page.onAllNodes(isHeading() and hasText("Dune")).fetchSemanticsNodes().isNotEmpty())
        assertFalse(has(says("Dune, the comic")))
    }

    @Test fun `what they read now is a list`() {
        service.anaShows()
        show(TheirStackKey("ana_reads", layout = Layout.List))
        appears("The Salt Road")
        title("Reading now").assertIsDisplayed()
        assertFalse(has(says("Emma")))
    }

    @Test fun `with nothing open it says so`() {
        service.anaShows { it.copy(books = it.books.filter { row -> row.status != "reading" }) }
        show(TheirStackKey("ana_reads", layout = Layout.List))
        appears("Nothing open right now.")
    }

    @Test fun `a stack that's gone is empty`() {
        service.anaShows()
        show(TheirStackKey("ana_reads", stackId = "gone"))
        appears("This stack is empty.")
        page.onNode(hasText("Its books may have moved.")).assertIsDisplayed()
        title("Stack").assertIsDisplayed()
    }

    @Test fun `days they hide aren't there, and nobody's told that they're unknown`() {
        service.anaShows {
            it.copy(bookcase = TheirBookcase(showDates = false), stacks = mapOf("s" to "Rainy days"), books = it.books.map { row -> if (row.status == "finished") row.on("s", 0).copy(finishedOn = null) else row })
        }
        show(TheirStackKey("ana_reads", stackId = "s"))
        appears("Low Tide")
        assertFalse(has(says("unknown")))
        assertFalse(has(says("2026")))
    }

    @Test fun `what they stopped sharing goes`() {
        service.anaShows()
        show(TheirStackKey("ana_reads", layout = Layout.List))
        appears("The Salt Road")
        hides()
        runBlocking { model.load() }
        appears("Ana Reyes' library isn't shared with you.")
        assertFalse(has(says("The Salt Road")))
    }

    @Test fun `somebody who's gone`() {
        show(TheirStackKey("gone_reads", stackId = "s"))
        appears("Profile not found")
    }

    @Test fun `books that don't come can be tried again, and old ones say that they're old`() {
        service.anaShows()
        service.before = { throw lost }
        show(TheirStackKey("ana_reads", layout = Layout.List))
        appears("Couldn't load these books")
        assertFalse(has(says("Nothing open right now.")))
        service.before = {}
        button("Try again").performClick()
        appears("The Salt Road")
        service.before = { throw BackendError(500, "500", "no") }
        runBlocking { model.load() }
        appears("These may be out of date.")
        page.onNode(says("The Salt Road") and hasClickAction()).assertIsDisplayed()
    }
}
