package live.bookworms.app.discover

import androidx.compose.foundation.lazy.grid.items
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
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
import live.bookworms.app.shell.Tab.Library
import live.bookworms.rules.FoundBook
import live.bookworms.rules.OutsideRating
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class DiscoverPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
    private val shown = hasText("Picked for you")

    private fun pick(title: String, author: String, reason: String = "", pages: Int? = 320, stars: Double? = 4.1, social: String? = null, shelf: String? = null) = Suggestion(
        title, if (shelf == null) null else "book-$title", FoundBook(title, authors = listOf(author), openLibraryId = title), reason,
        stars?.let { OutsideRating(it, 1200, "Open Library") }, pages, genres = listOf("fantasy"), social = social, onShelf = shelf == "want_to_read", shelf = shelf,
    )

    private fun fill() {
        service.books = listOf(row("Small Rain", "want_to_read", author = "Mara Ellison"))
        service.rows = listOf(
            SuggestionRow("picked", "Picked for you", "Chosen by Claude this week from your library", listOf(
                pick("The Lantern Keeper", "Mara Ellison", "You finished three books about lighthouses this year, and this one is told by the keeper who stays behind when the lamp goes electric."),
                pick("Winter Ferry", "Jonas Holm", "Short chapters and a storm, like The Tide Tables, which you gave five stars."),
            )),
            SuggestionRow("loved", "Because you loved Harbor Lights", items = listOf(
                pick("Small Rain", "Mara Ellison", "Set at sea", shelf = "want_to_read"), pick("Salt", "Ines Okafor", "Slow and hopeful", 212), pick("What the Tide Left", "Mara Ellison", "Same author", 401, 4.4),
                pick("The Keeper's Daughter", "Ruth Lindqvist", "Set at sea", 288), pick("Northlight", "Tomas Berg", "Slow and hopeful"), pick("Drift", "Ana Sousa", "Set at sea"),
                pick("A Map of Bells", "Lena Park", "Set at sea"), pick("Undertow", "Cal Wright", "Set at sea"), pick("Lee Shore", "Ivy Marsh", "Set at sea"),
            )),
            SuggestionRow("friends", "Friends loved", items = listOf(pick("The Glass Orchard", "Priya Nair", "Ana gave it five stars", 356, 4.3, "Ben wants to read it too"), pick("Paper Boats", "Joel Kim", "Ben gave it four and a half stars", 190))),
        )
    }

    private fun draw(name: String, until: SemanticsMatcher = shown, then: ComposeUiTest.() -> Unit = {}) {
        fill()
        picture(name, until = until, then = then) {
            MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { discover() } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
        }
    }

    private fun ComposeUiTest.tap(name: String) = onNode(hasClickAction() and (hasText(name) or hasContentDescription(name))).performClick()

    @Test fun `Discover in the Library`() = draw("discover")

    @Test fun `what else there is to do with one`() = draw("discover-menu") {
        onAllNodes(hasContentDescription("More options for The Lantern Keeper"))[0].performClick()
    }

    @Test fun `the filters`() = draw("discover-filter") { tap("Filter") }

    @Test fun `tuning your picks`() = draw("discover-tune") { tap("Tune your picks") }
}
