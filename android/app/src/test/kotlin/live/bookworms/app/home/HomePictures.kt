package live.bookworms.app.home

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.waitUntilAtLeastOneExists
import java.io.File
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.FinishEstimate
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
class HomePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))

    private fun draw(name: String, shown: SemanticsMatcher) = picture(name, until = shown, then = { waitUntilAtLeastOneExists(hasText("Good evening, Sam."), 5_000) }) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places() }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    @Test fun home() {
        service.books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", updated = "2026-12-29T09:00:00Z"),
            row("The Glass Orchard", percent = 63.0, author = "Theo Vance", updated = "2026-12-08T09:00:00Z"),
            row("Night Trains of the Upper Valley and Other Unreliable Timetables", percent = 99.6, author = "P. Q. Abernathy-Featherstone", updated = "2026-12-06T09:00:00Z"),
            row("The Quiet Tide", "want_to_read", author = "Ines Moreau"), row("Violet Hour", "want_to_read", author = "A. K. Lindqvist"),
            row("A Map of Rain", "want_to_read", author = "Sol Vega"), row("Winter Bees", "want_to_read", author = "Ida Strand"),
            row("Small Hours", "want_to_read", author = null), row("Hollow Pines", "want_to_read", author = "R. J. Okafor"),
        )
        service.stats = ReadingStats(
            "2026-12-29", mapOf("The Lantern Keeper" to FinishEstimate("223 pages left", 3.0, 14, "2027-01-12"), "The Glass Orchard" to FinishEstimate("3h 10m left")),
        )
        draw("home", hasText("Up next"))
    }

    @Test fun `home, one book on the go`() {
        service.books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"))
        draw("home-one", hasText("The Lantern Keeper"))
    }

    private fun pick(name: String, author: String, reason: String, average: Double, count: Int) =
        Suggestion(name, null, FoundBook(name, authors = listOf(author), openLibraryId = name), reason, OutsideRating(average, count, "Open Library"))
    private val picks = listOf(
        SuggestionRow(
            "picked", "Picked for you",
            items = listOf(
                pick("Salt and Lanterns", "Mara Ellison", "More by Mara Ellison", 4.2, 1204), pick("The Harbor at the End of Every Map", "Ines Moreau", "Because you loved The Glass Orchard", 4.0, 389),
                pick("Slow Weather", "Theo Vance", "Friends loved it", 3.9, 57),
            ),
        ),
    )

    @Test fun `home, nothing on the go`() {
        service.books = listOf(row("The Quiet Tide", "want_to_read", author = "Ines Moreau"), row("Violet Hour", "want_to_read", author = "A. K. Lindqvist"))
        service.quickRows = picks
        draw("home-empty", hasText("Find your next read"))
    }

    @Test fun `home, the first day`() {
        service.quickRows = picks
        draw("home-first", hasText("Find your next read"))
    }
}
