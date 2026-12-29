package live.bookworms.app.library

import androidx.compose.ui.test.hasText
import java.io.File
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@RunWith(RobolectricTestRunner::class)
class LibraryPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true))
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))

    private fun draw(name: String, shown: String) = picture(name, until = hasText(shown)) {
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Library) }) {}
    }

    @Test fun library() {
        service.books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", updated = "2026-12-09"),
            row("The Glass Orchard", percent = 63.0, author = "Theo Vance", updated = "2026-12-08"),
            row("Small Hours", percent = 0.0, author = null, updated = "2026-12-07"),
            row("Night Trains of the Upper Valley and Other Unreliable Timetables", percent = 99.6, author = "P. Q. Abernathy-Featherstone", updated = "2026-12-06"),
            row("Hollow Pines", "finished", 100.0, "R. J. Okafor", rating = 8, finished = "2026-12-01"),
            row("Salt and Starlight", "finished", 100.0, "June Hartley", rating = 10, finished = "2026-11-01"),
            row("Paper Boats", "finished", 100.0, "Lin Moreau", rating = 5, finished = "2026-10-01"),
            row("Winter Bees", "finished", 100.0, "Ida Strand", finished = "2026-09-01"),
            row("The Quiet Tide", "want_to_read", author = "Ines Moreau", updated = "2026-12-05"),
            row("Violet Hour", "want_to_read", author = "A. K. Lindqvist", updated = "2026-12-04"),
            row("A Map of Rain", "want_to_read", author = "Sol Vega", updated = "2026-12-03"),
            row("Clockmaker's Son", "did_not_finish", 12.0, "E. Marsh", rating = 3),
        )
        draw("library", "12 books, 4 read")
    }

    @Test fun `library, first start without a connection`() {
        service.before = { throw BackendError(null, "", "") }
        draw("library-offline", "You're not connected. Connect to see your books.")
    }
}
