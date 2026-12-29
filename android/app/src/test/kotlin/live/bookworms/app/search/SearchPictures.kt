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
import java.io.File
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Author
import live.bookworms.rules.FoundBook
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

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
        foundAuthors = { listOf(Author("Ada Lantern", "OL1A", years = "1902–1988", topWork = "The Marsh Road")) }
    }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))

    private fun draw(name: String, then: ComposeUiTest.() -> Unit) = picture(name, until = hasText("Find books, authors and comics, and your own books."), then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { select(Tab.Search) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    private fun ComposeUiTest.shows(what: SemanticsMatcher) = waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.type() {
        onNode(hasSetTextAction()).performTextInput("lantern")
        shows(hasText("Ada Lantern", substring = true))
        shows(hasText("Lanterns Over the Harbor"))
    }

    @Test fun `what's found`() = draw("search") { type() }

    @Test fun `added by hand`() = draw("add-by-hand") {
        type()
        val hand = hasClickAction() and hasText("Can't find it? Add it by hand")
        onNode(hand).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        shows(hasText("Add a book"))
    }
}
