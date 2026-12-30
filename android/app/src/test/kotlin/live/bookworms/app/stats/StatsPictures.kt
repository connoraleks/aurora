package live.bookworms.app.stats

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.THIS_YEAR
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.HistoryKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.StatsKey
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class StatsPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"))
        stats = someStats
        months = someMonths
        speeds = someSpeeds
        quickest = someQuickest
        teaser = THIS_YEAR.teaser
    }
    private val copies = copiesHere()

    private fun draw(name: String, open: OpenedPage, shown: SemanticsMatcher, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = shown, then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(open) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    @Test fun `your stats`() = draw("stats", StatsKey, hasText("Last 7 days"))

    @Test fun `your stats, the year`() = draw("stats-year", StatsKey, hasText("Last 7 days")) { onNode(hasContentDescription("Reading activity over the last year")).performScrollTo() }

    @Test fun `your stats, books in numbers`() = draw("stats-books", StatsKey, hasText("Your books in numbers")) { onNodeWithText("Last 7 days").performScrollTo() }

    @Test fun `your stats, how fast you read`() = draw("stats-speed", StatsKey, hasText("Quickest reads")) { onNodeWithText("Every day").performScrollTo() }

    @Test fun `your history`() = draw("history", HistoryKey("2026-12-28"), hasText("Show all 4"))

    @Test fun `your history, a day's entries`() = draw("history-day", HistoryKey("2026-12-28"), hasText("Show all 4")) { onNodeWithText("Show all 4").performScrollTo() }
}
