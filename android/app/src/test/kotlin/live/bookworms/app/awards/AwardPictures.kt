package live.bookworms.app.awards

import androidx.compose.foundation.lazy.grid.items
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasText
import java.io.File
import java.time.LocalDateTime
import live.bookworms.app.data.AwardAnswer
import live.bookworms.app.data.AwardSummary
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.AwardKey
import live.bookworms.app.shell.AwardsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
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
class AwardPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))

    private fun won(title: String, author: String, reason: String = "Won for Fiction", up: Boolean = false, shelf: String? = null) =
        Suggestion(title, shelf?.let { "book-$title" }, FoundBook(title, authors = listOf(author), openLibraryId = title), reason, OutsideRating(4.1, 900, "Open Library"), 312, shelf = shelf, whole = true, runnerUp = up)

    private fun fill() {
        service.awards = listOf(
            AwardSummary("pulitzer", "Pulitzer Prize", "American fiction and nonfiction since 1917", "Fiction and nonfiction", AwardSummary.Latest(2026, won("The Glass Orchard", "Priya Nair")), 3, 98),
            AwardSummary("booker", "Booker Prize", "The best novel written in English and published in the UK or Ireland", "Fiction and nonfiction", AwardSummary.Latest(2026, won("Winter Ferry", "Jonas Holm")), 0, 61),
            AwardSummary("womens", "Women's Prize for Fiction", "The best novel in English by a woman", "Fiction and nonfiction", AwardSummary.Latest(2026, won("Salt", "Ines Okafor")), 1, 31),
            AwardSummary("hugo", "Hugo Award", "Science fiction and fantasy, voted by fans", "Science fiction and fantasy", AwardSummary.Latest(2026, won("Northlight", "Tomas Berg")), 7, 74),
        )
        service.award = AwardAnswer(
            "Pulitzer Prize", "American fiction and nonfiction since 1917", "https://www.pulitzer.org", "fiction", 2020,
            listOf(AwardAnswer.Category("fiction", "Fiction"), AwardAnswer.Category("history", "History")), listOf(2020, 2010, 2000), 3, 98,
            listOf(
                SuggestionRow("2026", "2026", items = listOf(won("The Glass Orchard", "Priya Nair"), won("Paper Boats", "Joel Kim", "Finalist", up = true), won("Drift", "Ana Sousa", "Finalist", up = true))),
                SuggestionRow("2025", "2025", items = listOf(won("Small Rain", "Mara Ellison", shelf = "finished"), won("Undertow", "Cal Wright", "Finalist", up = true))),
                SuggestionRow("2024", "2024", items = listOf(won("A Map of Bells", "Lena Park"))),
            ),
        )
    }

    private fun draw(name: String, at: OpenedPage, until: String, then: ComposeUiTest.() -> Unit = {}) {
        fill()
        picture(name, until = hasText(until), then = then) {
            MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(at) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
        }
    }

    @Test fun `every award`() = draw("awards", AwardsKey, "Pulitzer Prize")

    @Test fun `one award`() = draw("award", AwardKey("pulitzer", "Pulitzer Prize"), "2026")
}
