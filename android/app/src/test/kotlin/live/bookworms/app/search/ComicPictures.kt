package live.bookworms.app.search

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.waitUntilExactlyOneExists
import java.io.File
import java.time.LocalDateTime
import kotlinx.coroutines.flow.map
import live.bookworms.app.data.ComicPage
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SeriesKey
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class ComicPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
    private val run = ComicSeries("33", "Tidebreakers (2019)", "Harbor Comics", 2019, null, 72, "issue")

    private fun draw(name: String, then: ComposeUiTest.() -> Unit = {}) {
        service.issues = listOf(ComicPage(
            (1..12).map { ComicIssue("m$it", "33", run.name, "$it", it.toDouble(), "${run.name} #$it", storeDate = "2019-%02d-13".format(it), kind = "issue") },
            true, (1..6).associate { "m$it" to "Tidebreakers, Vol. 1" },
        ))
        picture(name, until = hasText("Tidebreakers (2019) #1"), then = then) {
            MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(SeriesKey(run)) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
        }
    }

    @Test fun `a series`() = draw("comic-series")

    @Test fun `one of its issues`() = draw("comic-issue") {
        onNode(hasText("Tidebreakers (2019) #1")).performClick()
        waitUntilExactlyOneExists(hasText("Single issue"), 5_000)
    }
}
