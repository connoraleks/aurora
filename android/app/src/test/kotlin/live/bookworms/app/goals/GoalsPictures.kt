package live.bookworms.app.goals

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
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
import live.bookworms.app.shell.GoalsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class GoalsPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"))
        stats = december
    }
    private val copies = copiesHere()

    private fun draw(name: String, shown: SemanticsMatcher = hasText("Every day"), then: ComposeUiTest.() -> Unit = {}) = picture(name, until = shown, then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(GoalsKey) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    @Test fun `your goals`() = draw("goals")

    @Test fun `the year's goal`() = draw("goals-year") { onNodeWithContentDescription("Change your 2026 goal").performClick() }

    @Test fun `every day's goal`() = draw("goals-daily") { onNodeWithContentDescription("Change your daily goal").performScrollTo().performClick() }
}
