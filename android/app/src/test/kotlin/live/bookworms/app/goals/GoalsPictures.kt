package live.bookworms.app.goals

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.GoalsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.PaceUnit
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.WeekAverage
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class GoalsPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", id = "a").copy(totalPages = 320), row("Salt and Harbor", percent = 12.0, author = "Theo Vance", id = "b").copy(totalPages = 410),
            row("A Quiet Orchard", "want_to_read", author = "Ines Calder", id = "c"),
            row("Northern Glass", "finished", 100.0, author = "Priya Nair", id = "d"), row("Paper Tides", "want_to_read", author = "June Okafor", id = "e"), row("The Low Road Home", "want_to_read", author = "Owen Park", id = "f"),
        )
        mine = listOf(MyShelf("s1", "Winter reading", null, listOf("a", "c", "d", "e")))
        stats = december.copy(
            dailyAverage = DailyAverage(pages = 21, minutes = 12),
            finishGoals = listOf(FinishGoal("a", "book-a", "2027-01-10", remind = true), FinishGoal("b", "book-b", "2027-01-14", club = FinishGoal.Club("k", "Early Birds"))),
            shelfGoals = listOf(ShelfGoal("s1", "2027-03-20")), paceGoal = PaceGoal(PaceUnit.Pages, 18, 25, "2027-01-31"),
            weekAverages = listOf(WeekAverage("2026-12-08", 14), WeekAverage("2026-12-15", 9), WeekAverage("2026-12-22", 31), WeekAverage("2026-12-29", 22)),
        )
    }
    private val copies = copiesHere()

    private fun draw(name: String, shown: SemanticsMatcher = hasText("Every day"), then: ComposeUiTest.() -> Unit = {}) = picture(name, until = shown, then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(GoalsKey) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
    }

    @Test fun `your goals`() = draw("goals")

    @Test fun `books with a day`() = draw("goals-books") { onNodeWithContentDescription("Pick your own date for Salt and Harbor").performScrollTo() }

    @Test fun `a book's day`() = draw("goals-finish-by") { onNodeWithContentDescription("Change the date for The Lantern Keeper").performSemanticsAction(SemanticsActions.OnClick) }

    @Test fun `a new list of books`() = draw("goals-new-list", hasText("Add a list")) { onNodeWithText("Add a list").performSemanticsAction(SemanticsActions.OnClick) }

    @Test fun `reading a little more`() = draw("goals-more", hasText("Add a list")) { onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 9_999f) } }

    @Test fun `how much more`() = draw("goals-more-sheet") { onNodeWithContentDescription("Change how much you read a day").performSemanticsAction(SemanticsActions.OnClick) }

    @Test fun `the year's goal`() = draw("goals-year") { onNodeWithContentDescription("Change your 2026 goal").performClick() }

    @Test fun `every day's goal`() = draw("goals-daily") { onNodeWithContentDescription("Change your daily goal").performScrollTo().performClick() }
}
