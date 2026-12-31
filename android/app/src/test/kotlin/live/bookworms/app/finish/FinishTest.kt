package live.bookworms.app.finish

import android.os.Looper
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.RunningTimer
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.rules.Days
import live.bookworms.rules.Unlock
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class FinishTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()
    private val turns = StateRestorationTester(page)

    private val today = LocalDate.now().toString()
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 41.0, id = "c1").copy(rating = 9), row("Circe", id = "c2"))
        book = BookRow("book-c1", "Piranesi")
        today = this@FinishTest.today
    }
    private val places = Places().apply { open(BookKey("book-c1")) }

    private fun show(until: String? = null) {
        val copies = copiesHere()
        val account = Account(ME, "sam@example.com")
        turns.setContent { BookWormsTheme { CompositionLocalProvider(LocalHapticFeedback provides feel) { MainScreen(service, copies, account, places) {} } } }
        until { page.onAllNodes(if (until == null) hasContentDescription("Status: ", substring = true) else hasText(until)).fetchSemanticsNodes().isNotEmpty() }
    }

    private val felt = mutableListOf<HapticFeedbackType>()
    private val feel = object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
            felt += hapticFeedbackType
        }
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun has(tag: String) = page.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }

    /** Looks at each moment that passes, which an ordinary wait would skip over. */
    private fun seen(tag: String, ms: Long = 6_000): Boolean {
        page.mainClock.autoAdvance = false
        try {
            repeat((ms / 50).toInt()) {
                page.mainClock.advanceTimeBy(50)
                if (has(tag)) return true
            }
            return false
        } finally {
            page.mainClock.autoAdvance = true
        }
    }

    private fun remembers() = page.onNode(isToggleable() and hasText("I remember when"))
    private fun earlier() {
        page.onNode(hasClickAction() and hasContentDescription("Status: ", substring = true)).performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("before…", substring = true)).performClick()
        appears("I remember when")
    }

    // The moment

    @Test fun `finished, with a stamp once, and an Undo after it`() {
        show()
        button("I finished it").performClick()
        assertTrue(seen("stamp"))
        assertEquals(listOf(HapticFeedbackType.Confirm), felt)
        until { !has("stamp") }
        page.onNodeWithText("Finished. Nice one!").assertIsDisplayed()
        button("Undo").performClick()
        until { service.asked.any { it.startsWith("undo c1") } }
        assertTrue("Only once", !seen("stamp", 1_000))
    }

    @Test fun `turning the phone doesn't stamp again`() {
        show()
        button("I finished it").performClick()
        assertTrue(seen("stamp"))
        turns.emulateSavedInstanceStateRestore()
        assertTrue(!seen("stamp"))
    }

    @Test fun `your own choice plays`() {
        service.moment = "confetti"
        show()
        until { service.asked.contains("finishMoment") }
        button("I finished it").performClick()
        assertTrue(seen("confetti"))
    }

    @Test fun `without a buzz, when that's off`() {
        places.open(SettingsKey)
        show("Buzz as it lands")
        page.onNode(isToggleable() and hasText("Buzz as it lands")).performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasClickAction() and hasText("See it again")).performSemanticsAction(SemanticsActions.OnClick)
        assertTrue(seen("stamp"))
        assertEquals(listOf<HapticFeedbackType>(), felt)
    }

    @Test fun `or nothing does`() {
        service.moment = "none"
        show()
        until { service.asked.contains("finishMoment") }
        button("I finished it").performClick()
        appears("Finished. Nice one!")
        assertTrue(!seen("stamp", 2_000))
    }

    @Test fun `what finishing it earned you comes after the stamp`() {
        show()
        fun waits() = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
        waits()
        until { service.asked.contains("finishMoment") && service.asked.contains("newTrophies") }
        service.unseen = listOf(Unlock("doorstopper", 1, 1, yearly = false, threshold = 1))
        button("I finished it").performClick()
        assertTrue(seen("stamp"))
        page.mainClock.autoAdvance = false
        waits()
        page.mainClock.advanceTimeBy(1_000)
        assertTrue(has("stamp"))
        assertTrue("it waits for the stamp", page.onAllNodes(hasText("ACHIEVEMENT UNLOCKED")).fetchSemanticsNodes().isEmpty())
        page.mainClock.autoAdvance = true
        appears("ACHIEVEMENT UNLOCKED")
        page.onNodeWithText("Doorstopper").assertIsDisplayed()
    }

    @Test fun `with the phone's animations off it's a still stamp`() {
        Settings.Global.putFloat(RuntimeEnvironment.getApplication().contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 0f)
        service.moment = "confetti"
        show()
        until { service.asked.contains("finishMoment") }
        button("I finished it").performClick()
        assertTrue(seen("stamp"))
        assertTrue(!has("confetti"))
        until { !has("stamp") }
    }

    @Test fun `the note stands over the timer, and that over the tabs`() {
        service.timer = RunningTimer("c2", "book-c2", "Circe", null, Instant.now().toString(), null, 0)
        show()
        until { page.onAllNodes(hasContentDescription("Pause")).fetchSemanticsNodes().isNotEmpty() }
        button("I finished it").performClick()
        appears("Finished. Nice one!")
        val note = button("Undo").getUnclippedBoundsInRoot()
        val timer = named("Pause").getUnclippedBoundsInRoot()
        val tab = page.onNode(hasClickAction() and hasText("Home")).getUnclippedBoundsInRoot()
        assertTrue("$note over $timer", note.bottom <= timer.top)
        assertTrue("$timer over $tab", timer.bottom <= tab.top)
    }

    // The day

    @Test fun `read it before, on a day you don't remember`() {
        show()
        earlier()
        appears("Read it before")
        remembers().assertIsOff()
        page.onNodeWithText("It stays in your library as read, without counting toward any year or your time read.").assertIsDisplayed()
        button("Save").performClick()
        goes("I remember when")
        appears("Finished. Nice one!")
        assertEquals("finished" to null, service.books[0].run { status to finishedOn })
        assertTrue("Nothing plays for a book from before", !seen("stamp", 2_000))
    }

    @Test fun `read it today after all`() {
        show()
        earlier()
        remembers().performClick()
        page.onNodeWithText("Counts toward that year's books. Books read before you shelved them don't add to your time read.").assertIsDisplayed()
        page.onNode(hasClickAction() and hasContentDescription("Finished on: ", substring = true)).assertIsDisplayed()
        button("Save").performClick()
        assertTrue(seen("stamp"))
        assertEquals(today, service.books[0].finishedOn)
    }

    @Test fun `a wrong day is changed, and the rating stays`() {
        service.books = service.books.map { if (it.id == "c1") it.copy(status = "finished", percent = 100.0, finishedOn = "2026-05-14") else it }
        show()
        page.onNode(hasClickAction() and hasContentDescription("Status: ", substring = true)).performClick()
        page.waitForIdle()
        button("Change finish date…").performClick()
        appears("Finish date")
        remembers().assertIsOn()
        named("Finished on: May 14, 2026").performClick()
        page.waitForIdle()
        page.onNode(hasText("May 3, 2026", substring = true) and hasClickAction()).performClick()
        button("Set").performClick()
        page.waitForIdle()
        named("Finished on: May 3, 2026").assertIsDisplayed()
        button("Save").performClick()
        goes("I remember when")
        assertEquals("2026-05-03" to 9, service.books[0].run { finishedOn to rating })
        assertTrue(!seen("stamp", 1_000))
        page.onNodeWithText("Finished. Nice one!").assertDoesNotExist()
    }

    @Test fun `no day after today`() {
        show()
        earlier()
        remembers().performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasContentDescription("Finished on: ", substring = true)).performClick()
        page.waitForIdle()
        val tomorrow = Days.addDays(today, 1)
        if (tomorrow.take(7) == today.take(7)) page.onNode(hasText(Days.text(tomorrow, "MMMM d, yyyy"), substring = true) and hasClickAction()).assertIsNotEnabled()
        page.onNode(hasText(Days.text(today, "MMMM d, yyyy"), substring = true) and hasClickAction()).assertIsDisplayed()
    }

    @Test fun `it didn't save, so the sheet stays and says why`() {
        service.before = { if (it.startsWith("finishEarlier")) throw BackendError(500, "", "") }
        show()
        earlier()
        button("Save").performClick()
        appears("Couldn't save. Something went wrong on our end. Try again in a moment.")
        assertEquals("reading", service.books[0].status)
        assertNull(service.books[0].finishedOn)
        page.everyTargetIsBigEnough()
        named("Cancel").performClick()
        goes("I remember when")
    }
}
