package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubGoalKey
import live.bookworms.app.shell.ClubGoalsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What a club reads toward together, how it's set, and every club's you're in. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class GoalPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        withGoal()
        me = Me("Sam Reed", "sam")
    }

    private fun goal(name: String, until: String, day: String = "2026-07-02", page: OpenedPage = ClubGoalKey("tide"), then: ComposeUiTest.() -> Unit = {}) {
        service.itIs = Instant.parse("${day}T12:00:00Z")
        picture(name, until = hasText(until), then = then) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(page) }, { LocalDateTime.ofInstant(service.itIs, ZoneId.systemDefault()) }) {}
        }
    }

    @Test fun `this year's`() = goal("club-goal", "2026 club goal")

    @Test fun `and in December next year's`() {
        service.withGoal(SIXTY, PAGES)
        goal("club-goal-december", "2026 club goal", "2026-12-20", ClubGoalKey("tide", 2026))
    }

    @Test fun `before there's one`() {
        service.withGoal()
        service.goals = emptyMap()
        goal("club-goal-none", "Set the goal")
    }

    @Test fun `changing it`() = goal("club-goal-sheet", "Change the goal") {
        onNode(hasClickAction() and hasText("Change the goal")).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("Books finished")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `every club's`() = goal("club-goals", "Pick a club to see its goal.", page = ClubGoalsKey)
}
