package live.bookworms.app.shell

import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollToNode
import java.time.LocalDateTime
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.Session
import live.bookworms.app.data.TheirGoal
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.rules.Format
import live.bookworms.rules.FormatShare
import live.bookworms.rules.NumbersScope
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.PageStatus
import live.bookworms.rules.PageTheme
import live.bookworms.rules.PortraitNumber
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.ReaderPortrait
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ShellPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()

    /** With books, a goal and a portrait. The theme is on the page and across the app. */
    private fun you(name: String, words: String) {
        val sky = PageTheme(backdrop = "rain", accent = "sky", font = "rounded")
        service.books = listOf(
            row("The Salt Road", "reading", 62.0, "Ines Duarte"), row("Emma", "finished", author = "Jane Austen", rating = 9, finished = "2026-11-02"), row("Low Tide", "finished", author = "Tom Hale", rating = 7, finished = "2026-08-20"),
            row("Night Boats", "want_to_read", author = "Tom Hale"), row("Persuasion", "want_to_read", author = "Jane Austen"),
        )
        service.teaser = NumbersTeaser(NumbersScope("year", 2026), 31, listOf(NumbersTeaser.Genre("fantasy", "Fantasy", 9), NumbersTeaser.Genre("romance", "Romance", 6)), NumbersTeaser.Author("Ines Duarte", 4), 4.1)
        service.yourSpace = ProfileSpace(theme = sky, showsBooks = true, status = PageStatus("One more chapter", "2026-12-31T16:00:00Z", pinned = true))
        service.yourReading = {
            it.copy(goal = TheirGoal("books", 30, 12), year = 2026, portrait = ReaderPortrait(
                true, "Night-owl fantasy reader", listOf(FormatShare(Format.Physical, 60), FormatShare(Format.Audiobook, 40)), listOf(PortraitNumber("27", "in the last year"), PortraitNumber("350", "pages a book")), datesHidden = true,
            ))
        }
        service.theme = SavedTheme(backdrop = "rain", accent = "sky", font = "rounded")
        val themes = AppThemeStore(service, copies)
        runBlocking { themes.refresh(ME) }
        picture(name, theme = sky, until = hasContentDescription("Status: One more chapter", substring = true), then = { onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText(words)) }) {
            MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.You) }, { LocalDateTime.of(2026, 12, 31, 19, 0) }, themes) {}
        }
    }

    @Test fun `you, in a theme of your own`() = you("you", "@sam")

    @Test fun `your portrait and your bookcase`() = you("you-bookcase", "Change who can see it")
}
