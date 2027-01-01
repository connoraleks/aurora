package live.bookworms.app.search

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FoundComics
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SeriesAnswer
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.COPPER
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Author
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.FriendBook
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class SearchPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        books = listOf(row("The Lantern Keeper", "reading", 42.0, author = "Mara Ellison"), row("Lantern Season", "want_to_read", author = "Theo Vance"))
        found = {
            listOf(
                FoundBook("Lanterns Over the Harbor", authors = listOf("Ines Moreau"), publishedYear = 2021, openLibraryId = "OL1W"),
                FoundBook("The Lantern Keeper's Almanac and Other Unreliable Calendars", authors = listOf("P. Q. Abernathy-Featherstone"), publishedYear = 1998, openLibraryId = "OL2W"),
                FoundBook("Lantern", publishedYear = 2003, openLibraryId = "OL3W"),
            )
        }
        val lanterns = listOf("The Lantern Keeper", "The Second Lamp", "A Light at Low Tide", "The Long Watch")
        foundSeries = { listOf(BookSeries("lantern keepers", "Lantern Keepers", "Mara Ellison", 4, lanterns.take(3).map { BookSeries.Cover(it) })) }
        seriesOf = {
            SeriesAnswer("Mara Ellison", lanterns.mapIndexed { i, title ->
                FoundBook(title, authors = listOf("Mara Ellison"), publishedYear = 2015 + 2 * i, seriesPosition = i + 1.0, openLibraryId = "OL${20 + i}W", bookId = "book-The Lantern Keeper".takeIf { i == 0 })
            })
        }
        foundComics = { FoundComics(listOf(ComicSeries("5", "Lantern City (2015)", "Archaia", 2015, null, 12, "issue"))) }
        foundAuthors = { listOf(Author("Ada Lantern", "OL1A", years = "1902–1988", topWork = "The Marsh Road")) }
    }
    private val copies = copiesHere()

    private fun draw(name: String, then: ComposeUiTest.() -> Unit) = picture(name, until = hasText("Add another way"), then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { select(Tab.Search) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    private fun ComposeUiTest.shows(what: SemanticsMatcher) = waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.type() {
        onNode(hasSetTextAction()).performTextInput("lantern")
        for (words in listOf("Ada Lantern", "Lanterns Over the Harbor", "Lantern Keepers", "Lantern City (2015)")) shows(hasText(words))
    }

    @Test fun `before you type`() {
        service.withPeople()
        service.friendsLogs += listOf(FriendLog("leo", COPPER, 20.0, before(180), 2), FriendLog("ana", FriendBook("low", "Low Tide", "Tom Hale"), 10.0, before(190), 3))
        draw("search-start") { shows(hasText("Your friends are reading")) }
    }

    @Test fun `what's found`() = draw("search") { type() }

    @Test fun `a book that's held`() = draw("search-hold") {
        type()
        onNode(hasClickAction() and hasText("Lanterns Over the Harbor")).performScrollTo().performSemanticsAction(SemanticsActions.OnLongClick)
        shows(hasText("Reading now"))
    }

    @Test fun `a series of books`() = draw("book-series") {
        type()
        onNode(hasClickAction() and hasText("Lantern Keepers")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        shows(hasText("Add the other 3 books"))
    }

    @Test fun `added by hand`() = draw("add-by-hand") {
        type()
        val hand = hasClickAction() and hasText("Can't find it? Add it by hand")
        onNode(hand).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        shows(hasText("Add a book"))
    }
}
