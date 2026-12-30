package live.bookworms.app.stats

import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.Theme
import live.bookworms.rules.DayActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class StatsPartsTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun show(content: @Composable () -> Unit) {
        page.setContent { BookWormsTheme { content() } }
        page.waitForIdle()
    }

    private fun says(words: String) = page.onNodeWithContentDescription(words)

    @Test fun `each day of the week says once what was read`() {
        show { WeekBars(someStats.lastSevenDays, someStats.today) }
        for (words in listOf("Wednesday: 40 pages", "Thursday: Nothing logged", "Friday: 1 page", "Saturday: 1h listened", "Sunday: 188 pages", "Monday: 20 pages", "Tuesday: 35 pages · 1h 5m listened")) says(words).assertExists()
        // The amount over a bar and the letter under it would only say it again.
        page.onNodeWithText("188").assertDoesNotExist()
        page.onNodeWithText("W").assertDoesNotExist()
        page.onAllNodes(hasClickAction()).assertCountEquals(0)
    }

    @Test fun `a day opens`() {
        val opened = mutableListOf<String>()
        show { WeekBars(someStats.lastSevenDays, someStats.today, open = opened::add) }
        says("Sunday: 188 pages").performClick()
        says("Thursday: Nothing logged").performClick()
        assertEquals(listOf("2026-12-27", "2026-12-24"), opened)
    }

    @Test fun `a day read without a page count or a length says what's known`() {
        val days = someStats.lastSevenDays
        show { WeekBars(listOf(days[0], days[1].copy(percent = 12.0), days[2].copy(pages = 0, minutes = 25)) + days.drop(3), someStats.today) }
        says("Thursday: 12%").assertExists()
        says("Friday: 25m").assertExists()
    }

    /** How high the bar of a day is, in dp. */
    private fun bar(day: String): Int {
        val picture = says(day).captureToImage().asAndroidBitmap()
        val ground = picture.getPixel(1, picture.height / 2)
        // Left of the middle, where no letter and no amount reaches.
        val x = picture.width / 2 - 22
        return (0 until picture.height).count { picture.getPixel(x, it) != ground } / 2
    }

    @Test @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `the best day's bar is the highest, and a page still shows`() {
        show { Box(Modifier.background(Theme.colors.bg)) { WeekBars(someStats.lastSevenDays, someStats.today) } }
        val best = bar("Sunday: 188 pages")
        assertTrue("$best", best in 70..115)
        assertEquals(best * 40 / 188f, bar("Wednesday: 40 pages").toFloat(), 2f)
        assertTrue("${bar("Friday: 1 page")}", bar("Friday: 1 page") in 5..7)
        assertTrue("${bar("Thursday: Nothing logged")}", bar("Thursday: Nothing logged") in 3..4)
    }

    @Test @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `a day with only a timed sitting has a bar`() {
        show { Box(Modifier.background(Theme.colors.bg)) { WeekBars(listOf(someStats.lastSevenDays[1].copy(minutes = 25)) + someStats.lastSevenDays.drop(2), someStats.today) } }
        assertTrue("${bar("Thursday: 25m")}", bar("Thursday: 25m") in 5..7)
    }

    @Test fun `a goal says how far it is, once`() {
        show { GoalSummary(someStats.yearGoal!!, 2026) }
        page.onNodeWithText("23 of 24 books in 2026").assertExists()
        page.onNodeWithText("1 to go, 2 days left.").assertExists()
        page.onNodeWithText("95%").assertExists()
    }

    @Test fun `the year of squares says how many days had reading`() {
        val week = listOf(ReadingStats.Cell("2026-12-28", 1, DayActivity("2026-12-28", pages = 20)), ReadingStats.Cell("2026-12-29", 0), ReadingStats.Cell("2026-12-30", 0, future = true))
        show { YearOfSquares(List(53) { week }) }
        says("Reading activity over the last year").assert(hasStateDescription("53 days with reading"))
        page.onNodeWithText("Less").assertDoesNotExist()
    }

    @Test fun `the year's bars say which months had books`() {
        show { MonthBars(listOf(2, 0, 1) + List(9) { 0 }, through = 3) }
        says("Books finished each month").assert(hasStateDescription("January 2, March 1"))
        page.onNodeWithText("2").assertDoesNotExist()
    }

    @Test fun `a tile is one thing to hear`() {
        show { StatTile("Streak", "5", "Longest 21") }
        page.onNode(SemanticsMatcher("one") { node -> node.config.any { it.key.name == "Text" && it.value.toString() == "[STREAK, 5, Longest 21]" } }).assertExists()
    }
}
