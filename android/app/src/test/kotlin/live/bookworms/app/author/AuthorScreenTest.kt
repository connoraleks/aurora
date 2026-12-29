package live.bookworms.app.author

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.flow.map
import live.bookworms.app.data.AuthorAnswer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.Author
import live.bookworms.rules.FoundBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class AuthorScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun tower(position: Int, title: String, status: String) = row(title, status, author = "Stephen King", id = "t$position").let {
        it.copy(book = it.book.copy(seriesName = "The Dark Tower", seriesPosition = position.toDouble(), pageCount = 300))
    }

    private val service = FakeBackend().apply {
        books = listOf(tower(1, "The Gunslinger", "finished"), tower(2, "The Drawing of the Three", "reading"), row("Misery", "finished", author = "Stephen King", rating = 9, id = "m"))
        author = AuthorAnswer(
            Author("Stephen King", "OL2A", years = "1947– "),
            bio = "Stephen Edwin King is an American author of horror, supernatural fiction, suspense, crime, science-fiction, and fantasy novels. His books have sold hundreds of millions of copies.",
            books = listOf(FoundBook("Misery", authors = listOf("Stephen King"), openLibraryId = "OL4W"), FoundBook("The Waste Lands", authors = listOf("Stephen King"), seriesName = "The Dark Tower", seriesPosition = 3.0, openLibraryId = "OL3W")) +
                (1..20).map { FoundBook("Novel $it", authors = listOf("Stephen King"), publishedYear = 1970 + it, openLibraryId = "OL${100 + it}W", googleBooksId = "g$it") },
            friends = AuthorAnswer.Friends(listOf(AuthorAnswer.Friend("u1", "Sam")), "Sam has read 4 of their books and liked It best."),
            favorite = false,
        )
    }
    private val opened = mutableListOf<String>()

    private fun show(key: AuthorKey = AuthorKey("Stephen King")) {
        val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
        val adding = Adding(service, shelf, BookActions(service, shelf, Notes()))
        val model = AuthorModel(service, shelf, key)
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { AuthorScreen(model, adding, opened::add) {} } }
        }
        // Your books are read from the phone first, which takes a moment of its own.
        page.waitUntil(5_000) { page.waitForIdle(); shelf.books.value != null && model.state.value.run { answer != null || failed } }
        page.waitForIdle()
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun says(words: String) = page.onNode(hasText(words)).performScrollTo().assertIsDisplayed()
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty() }

    @Test fun `who they are, and your numbers with them`() {
        show()
        heading("Stephen King").assertIsDisplayed()
        says("Born 1947")
        page.onNode(hasContentDescription("2 books read")).assertExists()
        page.onNode(hasContentDescription("300 pages")).assertExists()
        page.onNode(hasContentDescription("4.5 stars, your average")).assertExists()
        says("Sam has read 4 of their books and liked It best.")
        says("Some results powered by Google.")
        page.everyTargetIsBigEnough()
    }

    @Test fun `the bio opens, and says where it's from`() {
        show()
        named("Show more about this author").performScrollTo().performClick()
        named("Show less about this author").assertExists()
        button("From Open Library").performScrollTo().performClick()
        assertEquals("https://openlibrary.org/authors/OL2A", shadowOf(page.activity).nextStartedActivity.dataString)
    }

    @Test fun `a series in order, and the one to read next`() {
        show()
        heading("The Dark Tower").performScrollTo().assertIsDisplayed()
        says("1 of 3 read")
        says("2 · Reading")
        heading("Up next").performScrollTo().assertIsDisplayed()
        says("The Dark Tower, book 3")
        named("Want to read The Waste Lands").performScrollTo().performClick()
        appears("In Want to read")
        assertTrue("shelve cat-The Waste Lands want_to_read null" in service.asked)
    }

    @Test fun `yours open their page, and others are looked up first`() {
        show()
        named("Misery, Read").performScrollTo().performClick()
        named("Novel 1, Not in your library").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened.size == 2 }
        assertEquals(listOf("book-m", "cat-Novel 1"), opened)
    }

    @Test fun `the books that stand alone, in the order you pick, the rest behind a button`() {
        show()
        heading("On their own").performScrollTo().assertIsDisplayed()
        page.onNode(hasContentDescription("Novel 15, Not in your library")).assertDoesNotExist()
        button("Show all 21").performScrollTo().performClick()
        named("Novel 15, Not in your library").assertExists()
        button("Show all 21").assertDoesNotExist()
        named("Most read, change the order").performScrollTo().performClick()
        button("Newest").performClick()
        named("Newest, change the order").assertExists()
        named("Want to read Novel 20").performScrollTo().performClick()
        appears("Novel 20, Want to read")
        page.everyTargetIsBigEnough()
    }

    @Test fun `a favorite is told, and a page is shared`() {
        show()
        fun on(says: String) = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, says)
        button("Favorite").performScrollTo().assert(on("Off")).performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "setFavoriteAuthor Stephen King true" in service.asked }
        button("Favorite").assert(on("On"))
        button("Share").performClick()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals("https://bookworms.live/authors/Stephen%20King?key=OL2A", sent.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `without the catalog your own are there, and it can be asked again`() {
        service.before = { if (it.startsWith("authorPage")) throw BackendError(500, "", "") }
        show()
        appears("Couldn't load the books by Stephen King. Try again in a moment.")
        named("Misery, Read").assertExists()
        button("Favorite").performScrollTo().assertIsNotEnabled()
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("On their own")
        appears("Novel 1, Not in your library")
    }

    @Test @Config(qualifiers = "w411dp-h891dp-xhdpi", fontScale = 2f) fun `with the largest text everything is still there`() {
        show()
        says("Born 1947")
        says("1 of 3 read")
        page.everyTargetIsBigEnough()
    }
}
