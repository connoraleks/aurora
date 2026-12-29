package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import kotlin.time.Duration.Companion.seconds
import live.bookworms.app.data.LogEvent
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ReadingLogTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val deleted = mutableListOf<Long>()

    private fun show(log: List<LogEvent>?, started: String? = "2026-12-03") {
        page.setContent { BookWormsTheme { Column(Modifier.verticalScroll(rememberScrollState())) { ReadingLog(log, started, "2026-12-29") { deleted += it.id } } } }
        page.waitForIdle()
    }

    private fun entry(id: Long, page: Int?, percent: Double, day: Int, note: String? = null, chapter: String? = null, minutes: Int? = null, seconds: Int? = null) =
        LogEvent(id, "physical", percent, page, seconds, chapter, note, "2026-12-${day}T12:00:00Z", minutes)

    private fun row() = page.onNode(hasClickAction() and hasText("Reading log"))
    private fun says(words: String) = page.onNodeWithText(words).assertExists()
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()

    private val five = listOf(
        entry(5, 112, 41.8, 14, "The albatross!", "Chapter 12", 25), entry(4, 90, 33.0, 13), entry(3, 60, 22.0, 12), entry(2, 30, 11.0, 11), entry(1, 10, 3.0, 10),
    )

    @Test fun `closed it says where you last were`() {
        show(five)
        row().assert(hasText("Page 112 on Dec 14"))
        isGone("The albatross!")
    }

    @Test fun `an entry says what it added, and all it knows`() {
        show(five)
        row().performClick()
        says("Started Dec 3")
        says("Page 112")
        says("+22 pages · 41% · Chapter 12 · 25 min")
        says("The albatross!")
        says("Dec 14")
        says("+30 pages · 33%")
    }

    @Test fun `the latest three, then all`() {
        show(five)
        row().performClick()
        says("Page 60")
        says("+30 pages · 22%")
        isGone("Page 30")
        page.onNodeWithText("Show all 5").performScrollTo().performClick()
        says("Page 10")
        says("+10 pages · 3%")
        page.onNodeWithText("Show fewer").performScrollTo().performClick()
        page.waitForIdle()
        isGone("Page 10")
    }

    @Test fun `listened, and only a percent`() {
        show(listOf(entry(2, null, 41.8, 14, seconds = 8040), entry(1, null, 12.0, 13)))
        row().performClick()
        says("2h 14m in")
        says("41%")
        says("12%")
        isGone("Show all 2")
    }

    @Test fun `deleting an entry asks`() {
        show(five)
        row().performClick()
        val delete = page.onAllNodes(hasClickAction() and hasContentDescription("Delete this entry"))
        delete.assertCountEquals(3)
        delete[1].performScrollTo().performClick()
        says("Delete this entry?")
        says("It comes off your reading log, with its note.")
        page.onNode(hasClickAction() and hasText("Cancel")).performClick()
        assertEquals(emptyList<Long>(), deleted)
        delete[1].performClick()
        page.onNode(hasClickAction() and hasText("Delete") and hasAnyAncestor(isDialog())).performClick()
        assertEquals(listOf(4L), deleted)
    }

    @Test fun `nothing logged yet`() {
        show(emptyList(), started = null)
        row().assert(hasText("Nothing yet")).performClick()
        says("Your log entries will show up here.")
    }

    @Test fun `a log nobody could load doesn't say there's nothing`() {
        show(null)
        row().performClick()
        isGone("Nothing yet")
        isGone("Your log entries will show up here.")
        says("It isn't loaded yet.")
        says("Started Dec 3")
    }

    @Test fun `every target takes a finger`() {
        show(five)
        row().performClick()
        page.everyTargetIsBigEnough()
    }
}
