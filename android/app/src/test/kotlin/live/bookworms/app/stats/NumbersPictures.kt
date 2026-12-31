package live.bookworms.app.stats

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.NumbersBooksKey
import live.bookworms.app.shell.NumbersKey
import live.bookworms.app.shell.Places
import live.bookworms.rules.NumbersChart
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class NumbersPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"))
    }
    private val copies = copiesHere()

    private fun draw(name: String, open: OpenedPage, shown: SemanticsMatcher, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = shown, then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(open) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    @Test fun `your books in numbers`() = draw("numbers", NumbersKey(), hasText("Ratings"))

    @Test fun `your books in numbers, authors and decades`() = draw("numbers-authors", NumbersKey(), hasText("Ratings")) { onNodeWithText("Decades").performScrollTo() }

    @Test fun `your books in numbers, the end`() = draw("numbers-length", NumbersKey(), hasText("Ratings")) { onNodeWithText("How you read them").performScrollTo() }

    @Test fun `the books behind a number`() = draw("numbers-books", NumbersBooksKey("2026", NumbersChart.GENRE, "mystery"), hasText("Mystery in 2026"))
}
