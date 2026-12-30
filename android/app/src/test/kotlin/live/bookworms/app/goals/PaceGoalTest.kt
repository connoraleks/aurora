package live.bookworms.app.goals

import androidx.compose.runtime.getValue
import androidx.compose.ui.input.key.type
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.stats.someStats
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.PaceUnit
import live.bookworms.rules.WeekAverage
import org.junit.Assert.assertEquals
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** "Read a little more" on the Goals page. */
class PaceGoalTest : OnGoalsPage() {
    private val changes get() = service.asked.filter { "PaceGoal" in it }

    init {
        service.stats = someStats.copy(
            dailyAverage = DailyAverage(pages = 21, minutes = 12), paceGoal = PaceGoal(PaceUnit.Pages, 18, 25, "2027-01-31"),
            weekAverages = listOf(WeekAverage("2026-12-08", 14, 5), WeekAverage("2026-12-15", 0, 9), WeekAverage("2026-12-22", 1_020, 20), WeekAverage("2026-12-29", 22, 12)),
        )
    }

    private fun change() {
        called("Change how much you read a day").performScrollTo().performClick()
        appears("Remove the goal")
    }

    @Test fun `how it's going, and the last four weeks`() {
        show()
        appears("22 pages a day, up from 18")
        assertEquals(listOf("Books to read", "Read a little more"), listOf("Books to read", "Read a little more").sortedBy { heading(it).place().top })
        page.onNode(hasText("22 pages a day, up from 18") and hasText("Your goal is 25 by January 31.")).assertExists()
        page.onNode(hasContentDescription("Pages a day by week: Dec 8 14, Dec 15 0, Dec 22 1,020, Now 22. Your goal is 25.")).assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a running goal is changed from where it started`() {
        show()
        appears("Read a little more")
        change()
        page.onNodeWithText("You started at 18 a day.").assertExists()
        called("By: Jan 31, 2027").performClick()
        pickDay("January 30, 2027")
        type("18")
        appears("Pick more than the 18 you read when you started.")
        button("Save").assertIsNotEnabled()
        type("30")
        button("Save").performClick()
        goes("Remove the goal")
        assertEquals(listOf("savePaceGoal pages 18 30 2027-01-30"), changes)
        appears("Your goal is 30 by January 30.")
    }

    @Test fun `a goal is set from what you read now`() {
        service.stats = service.stats.copy(paceGoal = null)
        show()
        appears("You read about 21 pages on an average day now. Aim a little higher and watch it climb, week by week.")
        called("Set a goal to read a little more").performScrollTo().performClick()
        appears("You read about 21 a day now.")
        page.onNode(hasSetTextAction() and hasText("25")).assertExists()
        called("By: Dec 31, 2026").assertDoesNotExist()
        isGone("Remove the goal")
        more("Pages a day").performClick()
        type("21")
        appears("Pick more than the 21 you read now.")
        type("26")
        button("Save").performClick()
        goes("You read about 21 a day now.")
        assertEquals(listOf("savePaceGoal pages 21 26 2027-01-31"), changes)
    }

    @Test fun `a goal you reached makes way for a new one`() {
        service.stats = service.stats.copy(paceGoal = PaceGoal(PaceUnit.Minutes, 8, 12, "2027-01-31"))
        show()
        appears("You reached your goal of 12.")
        page.onNode(hasContentDescription("Minutes a day by week: Dec 8 5, Dec 15 9, Dec 22 20, Now 12. Your goal is 12.")).assertExists()
        button("Set a new goal").performScrollTo().performClick()
        appears("You read about 12 a day now.")
        appears("Minutes a day")
        button("Save").performClick()
        goes("You read about 12 a day now.")
        assertEquals(listOf("savePaceGoal minutes 12 14 2027-01-31"), changes)
    }

    @Test fun `it starts from reading, so without any there's no button`() {
        service.stats = service.stats.copy(paceGoal = null, dailyAverage = DailyAverage())
        show()
        appears("Log some reading first. This goal starts from what you read on an average day.")
        page.onNodeWithText("Set a goal").assertDoesNotExist()
    }

    @Test fun `the goal is taken away`() {
        show()
        appears("Read a little more")
        change()
        button("Remove the goal").performScrollTo().performClick()
        goes("Remove the goal")
        assertEquals(listOf("removePaceGoal"), changes)
        appears("You read about 21 pages on an average day now.")
    }

    @Test fun `who reads all day can still aim for the most there is`() {
        service.stats = service.stats.copy(paceGoal = null, dailyAverage = DailyAverage(pages = 700))
        show()
        appears("You read about 700 pages")
        called("Set a goal to read a little more").performScrollTo().performClick()
        appears("You read about 499 a day now.")
        button("Save").performClick()
        goes("You read about 499 a day now.")
        assertEquals(listOf("savePaceGoal pages 499 500 2027-01-31"), changes)
    }

    @Test fun `what didn't save stays in the sheet`() {
        service.before = { if ("PaceGoal" in it) throw BackendError(null, "offline", "") }
        show()
        appears("Read a little more")
        change()
        type("40")
        button("Save").performClick()
        appears(BookActions.OFFLINE)
        page.onNode(hasSetTextAction() and hasText("40")).assertExists()
    }

    @Test @Config(qualifiers = "w320dp-h600dp-xhdpi")
    fun `at the largest text on a small phone everything can still be pressed`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        appears("Read a little more")
        page.everyTargetIsBigEnough()
        change()
        page.everyTargetIsBigEnough()
    }
}
