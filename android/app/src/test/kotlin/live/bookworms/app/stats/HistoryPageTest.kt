package live.bookworms.app.stats

import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import java.util.TimeZone
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.Notes
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.design.heard
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class HistoryPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        months = someMonths
        books = listOf(row("Piranesi", id = "id-Piranesi"), row("Emma", id = "id-Emma"), row("Fog", id = "id-Fog"))
    }
    private val opened = mutableListOf<String>()
    private val zone = TimeZone.getDefault()

    @After fun back() = TimeZone.setDefault(zone)

    private fun show(day: String? = null) {
        TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
        val shelf = ShelfModel(service, copiesHere(), ME)
        val model = HistoryModel(service, shelf, BookActions(service, shelf, Notes()), day) { service.today }
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { HistoryPage(model, shelf, opened::add) {} } }
        }
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun heading(name: String) = isHeading() and hasText(name)
    private fun button(name: String) = hasClickAction() and (hasText(name) or hasContentDescription(name))
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performScrollTo().performClick()
    }
    /** What a dialog asks for. */
    private fun answer(name: String) {
        val what = hasClickAction() and hasText(name) and !hasContentDescription("Delete this entry")
        there(what)
        page.onNode(what).performClick()
    }
    private fun place(what: SemanticsMatcher) = page.onNode(what).getUnclippedBoundsInRoot()
    private val days = hasContentDescription(", December ", substring = true) or hasContentDescription(", November ", substring = true)

    @Test fun `this month, with today under it`() {
        show()
        there(heading("December 2026"))
        there(hasText("4 reading days"))
        there(hasText("283 pages · 1h 5m listened"))
        there(heading("Tuesday, December 29"))
        there(button("Tuesday, December 29: 35 pages") and isSelected())
        there(button("Monday, December 28: 228 pages") and !isSelected())
        there(button("Friday, December 25: Nothing logged"))
        there(button("Saturday, December 26: Marked as read to keep your streak"))
        assertTrue(place(button("Monday, December 28: 228 pages")).left < place(button("Tuesday, December 29: 35 pages")).left)
        assertTrue(place(button("Monday, December 28: 228 pages")).top > place(button("Saturday, December 26: Marked as read to keep your streak")).top)
        there(hasText("Page 283"))
        there(hasText("8:05", substring = true))
        gone(button("Today"))
        page.everyTargetIsBigEnough(narrow = days)
    }

    @Test fun `a day to come is no button, and TalkBack doesn't say it`() {
        show()
        there(hasText("4 reading days"))
        gone(hasContentDescription("Wednesday, December 30", substring = true))
        assertTrue(page.activity.heard().all.none { "December 30" in it.description.orEmpty() || it.text == "30" })
    }

    @Test fun `a picked day shows each book with its entries`() {
        show()
        tap(button("Monday, December 28: 228 pages"))
        there(heading("Monday, December 28"))
        there(button("Monday, December 28: 228 pages") and isSelected())
        for (words in listOf("228 pages", "188 pages", "40 pages", "Page 248", "Page 200", "Page 160")) there(hasText(words, substring = true))
        gone(hasText("The statues!"))
        tap(button("Show all 4"))
        there(hasText("The statues!"))
        tap(button("Show fewer"))
        gone(hasText("The statues!"))
        tap(hasClickAction() and hasText("Emma"))
        assertEquals(listOf("book-Emma"), opened)
        page.everyTargetIsBigEnough(narrow = days)
    }

    @Test fun `a day without anything says so`() {
        show()
        tap(button("Friday, December 25: Nothing logged"))
        there(heading("Friday, December 25"))
        there(hasText("Nothing logged"))
    }

    @Test fun `today without anything says not yet`() {
        service.months = emptyMap()
        show()
        there(hasText("Nothing logged yet today"))
        page.onNode(button("Previous month")).assertIsNotEnabled()
        page.onNode(button("Next month")).assertIsNotEnabled()
    }

    @Test fun `the arrows turn the months, and Today leads back`() {
        show()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(button("Previous month, November 2026")).fetchSemanticsNodes().isNotEmpty() }
        page.onNode(button("Next month")).assertIsNotEnabled()
        tap(button("Previous month, November 2026"))
        there(heading("November 2026"))
        there(heading("Friday, November 20"))
        there(hasText("40 pages"))
        page.onNode(button("Next month, December 2026")).assertIsEnabled()
        tap(button("Previous month, October 2026"))
        there(heading("October 2026"))
        page.onNode(button("Previous month")).assertIsNotEnabled()
        tap(button("Today"))
        there(heading("Tuesday, December 29"))
        gone(button("Today"))
    }

    @Test fun `it opens on the day it was asked for`() {
        show("2026-12-28")
        there(heading("Monday, December 28"))
        there(button("Today"))
    }

    @Test fun `an entry is deleted once you said so`() {
        show()
        tap(button("Delete this entry"))
        there(hasText("Delete this entry?"))
        there(hasText("It comes off your reading log, with its note."))
        answer("Cancel")
        gone(hasText("Delete this entry?"))
        assertEquals(0, service.asked.count { it.startsWith("deleteLog") })
        tap(button("Delete this entry"))
        answer("Delete")
        gone(hasText("Page 283"))
        there(hasText("Nothing logged yet today"))
        assertEquals(listOf("deleteLog 37"), service.asked.filter { it.startsWith("deleteLog") })
    }

    @Test fun `one that couldn't be deleted is back, with why`() {
        service.before = { if (it.startsWith("deleteLog")) throw BackendError(500, "x", "No") }
        show()
        tap(button("Delete this entry"))
        answer("Delete")
        there(hasText("That didn't save."))
        answer("OK")
        gone(hasText("That didn't save."))
        there(hasText("Page 283"))
    }

    @Test fun `a month that doesn't come can be asked for again`() {
        service.before = { if (it.startsWith("history")) throw BackendError(null, "offline", "") }
        show()
        there(hasText("Couldn't load this month. Check your connection and try again."))
        // Its days are there all the same, and say nothing of what was read.
        there(button("Monday, December 28"))
        service.before = {}
        tap(button("Try again"))
        there(hasText("Page 283"))
        gone(hasText("Couldn't load", substring = true))
    }

    @Test fun `until a month comes it says it's loading`() {
        service.before = { if (it.startsWith("history")) CompletableDeferred<Unit>().await() }
        show()
        there(hasContentDescription("Loading this month"))
        there(heading("December 2026"))
        gone(hasText("Nothing logged", substring = true))
    }

    @Test fun `the time is as the phone writes it`() {
        Settings.System.putString(page.activity.contentResolver, Settings.System.TIME_12_24, "24")
        show()
        there(hasText("20:05"))
    }

    @Test @Config(qualifiers = "w700dp-h960dp-xhdpi")
    fun `from 600 wide the day stands beside the month`() {
        show()
        there(heading("Tuesday, December 29"))
        assertTrue(place(heading("Tuesday, December 29")).left > place(button("Tuesday, December 29: 35 pages")).right)
        page.everyTargetIsBigEnough(narrow = days)
    }

    @Test @Config(qualifiers = "w360dp-h740dp-xhdpi")
    fun `with large text the month has a line of its own`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        there(hasText("4 reading days"))
        there(button("Previous month, November 2026"))
        assertTrue(place(heading("December 2026")).bottom <= place(button("Previous month, November 2026")).top + 1.dp)
        page.everyTargetIsBigEnough(narrow = days)
    }
}
