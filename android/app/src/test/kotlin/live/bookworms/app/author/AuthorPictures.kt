package live.bookworms.app.author

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import java.io.File
import java.time.LocalDateTime
import live.bookworms.app.data.AuthorAnswer
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.Author
import live.bookworms.rules.FoundBook
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class AuthorPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
    private val mara = "Mara Ellison"

    private fun lantern(position: Int, title: String, status: String) = row(title, status, author = mara, id = "l$position").let {
        it.copy(book = it.book.copy(seriesName = "The Lantern Books", seriesPosition = position.toDouble(), pageCount = 384))
    }

    private fun draw(name: String, shown: SemanticsMatcher, then: ComposeUiTest.() -> Unit = {}) {
        service.books = listOf(
            lantern(1, "The Lantern Keeper", "finished"), lantern(2, "The Lantern Thief", "reading"),
            row("Small Rain", "finished", author = mara, rating = 9), row("Harbor Lights", "want_to_read", author = mara),
        )
        fun other(title: String, year: Int, position: Double? = null) = FoundBook(
            title, authors = listOf(mara), publishedYear = year, openLibraryId = title, seriesName = position?.let { "The Lantern Books" }, seriesPosition = position,
            coverUrl = "https://covers.example/$year.jpg",
        )
        service.author = AuthorAnswer(
            Author(mara, "OL1A", years = "1964– "),
            bio = "Mara Ellison grew up in a lighthouse on the north coast and has been writing about people who keep watch ever since. Her novels have been translated into thirty languages.",
            books = listOf(
                other("The Lantern Bearers", 2016, 3.0), other("The Lantern War", 2019, 4.0), other("Small Rain", 2004), other("Harbor Lights", 2008),
                other("Winter Ferry", 1998), other("The Keeper's Daughter", 2001), other("Salt", 1995), other("What the Tide Left", 2022),
            ),
            friends = AuthorAnswer.Friends(listOf(AuthorAnswer.Friend("u1", "Ana"), AuthorAnswer.Friend("u2", "Ben")), "Ana and Ben have read them. Ana liked The Lantern Keeper best."),
            favorite = true,
        )
        picture(name, until = shown, then = then) {
            MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(AuthorKey(mara)) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
        }
    }

    @Test fun `an author`() = draw("author", hasText("The Lantern Books, book 3"))

    @Test fun `an author's other books`() = draw("author-books", hasText("On their own")) {
        onNode(hasContentDescription("Winter Ferry, Not in your library")).performScrollTo()
    }
}
