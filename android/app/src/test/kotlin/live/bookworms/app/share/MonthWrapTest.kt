package live.bookworms.app.share

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isNotEnabled
import androidx.compose.ui.test.isOff
import androidx.compose.ui.test.isOn
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Moment
import live.bookworms.rules.WrapLine
import live.bookworms.rules.WrapMonth
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

class MonthWrapTest : OnPicture() {
    private var today = "2026-12-03"
    private var open by mutableStateOf(true)
    private val model by lazy { MonthWrapModel(service) { today } }
    private val full = "That's a full picture. Switch one off to swap in another."

    init {
        service.wraps = listOf(
            WrapMonth("2026-12", "December 2026", listOf(WrapLine("pages", "90 pages read"), WrapLine("days", "2 days reading"))),
            WrapMonth(
                "2026-11", "November 2026", hasCovers = true,
                stats = listOf(WrapLine("books", "4 books finished"), WrapLine("pages", "812 pages read"), WrapLine("hours", "3 hours listened"), WrapLine("days", "17 days reading"), WrapLine("streak", "9 days in a row")),
            ),
        )
    }

    private fun show() = turn.setContent { BookWormsTheme { if (open) MonthWrapSheet(model, next ?: studio, files) { open = false } } }
    private fun switch(name: String) = page.onNode(isToggleable() and hasText(name))
    private fun flip(name: String) {
        there(isToggleable() and hasText(name) and isEnabled())
        switch(name).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun on(name: String) = there(isToggleable() and hasText(name) and isOn())
    private fun off(name: String) = there(isToggleable() and hasText(name) and isOff())
    private fun month(name: String) {
        page.onNode(button("Month: November 2026").or(button("Month: December 2026"))).performClick()
        page.onNode(hasText(name) and hasClickAction()).performClick()
    }
    private fun asked() = pictures.last()

    @Test fun `in a month's first week it opens on the month before, with the first four numbers`() {
        show()
        there(button("Month: November 2026"))
        there(hasText("My month in books"))
        there(hasText("On the picture (up to 4)"))
        for (line in listOf("4 books finished", "812 pages read", "3 hours listened", "17 days reading", "The month's covers")) on(line)
        off("9 days in a row")
        page.everyTargetIsBigEnough()
    }

    @Test fun `later on it's this month`() {
        today = "2026-12-08"
        show()
        there(button("Month: December 2026"))
        gone(hasText("The month's covers"))
        there(hasText("Pages, time and days come from what you logged."))
    }

    @Test fun `a full picture takes no more, and says so`() {
        show()
        on("4 books finished")
        there(hasText(full))
        there(isToggleable() and hasText("9 days in a row") and isNotEnabled())
        flip("812 pages read")
        there(hasText("Imported books count as finished. Pages, time and days come from what you logged."))
        flip("9 days in a row")
        there(hasText(full))
        tap("See the picture")
        until { pictures.isNotEmpty() }
        assertEquals("picture ${Moment.Month("2026-11", "November 2026", listOf("books", "hours", "days", "streak"), true)} square night", asked())
    }

    @Test fun `one number always stays`() {
        today = "2026-12-20"
        show()
        flip("90 pages read")
        there(isToggleable() and hasText("2 days reading") and isOn() and isNotEnabled())
    }

    @Test fun `another month has its own, and this one is as you left it`() {
        show()
        flip("812 pages read")
        flip("The month's covers")
        month("December 2026")
        on("90 pages read")
        month("November 2026")
        off("812 pages read")
        off("The month's covers")
        tap("See the picture")
        until { pictures.isNotEmpty() }
        assertTrue(asked(), asked().contains("show=[books, hours, days], covers=false"))
    }

    @Test fun `closing the picture goes back to the choices, also after the phone was turned`() {
        show()
        flip("812 pages read")
        tap("See the picture")
        ready()
        turn.emulateSavedInstanceStateRestore()
        ready()
        assertEquals("not drawn twice", 1, pictures.size)
        page.onAllNodes(button("Close"))[1].performSemanticsAction(SemanticsActions.OnClick)
        gone(hasText("Share as picture"))
        off("812 pages read")
        assertTrue(open)
        tap("Close")
        until { !open }
    }

    @Test fun `without anything read there's nothing to wrap`() {
        service.wraps = emptyList()
        show()
        there(hasText("Nothing to wrap yet"))
        there(hasText("Finish a book or log some reading and the month shows up here."))
        gone(button("See the picture"))
    }

    @Test fun `when it can't be loaded it can be tried again`() {
        service.before = { throw BackendError(null, "offline", "") }
        show()
        there(hasText("Couldn't load your months"))
        there(hasText("Check your connection and try again."))
        service.before = {}
        tap("Try again")
        there(button("Month: November 2026"))
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `at the largest text everything can still be tapped`() {
        show()
        on("4 books finished")
        page.everyTargetIsBigEnough()
    }
}
