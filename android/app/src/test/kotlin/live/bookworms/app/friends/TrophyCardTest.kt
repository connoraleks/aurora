package live.bookworms.app.friends

import android.os.Looper
import android.provider.Settings
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.imePadding
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.center
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.test.espresso.Espresso
import java.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.auth.keyboard
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.FinishMoment
import live.bookworms.rules.Unlock
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter.from

/** The card that shows what you just earned. */
class TrophyCardTest : OnPeople() {
    private val worm = Unlock("bookworm", 2, 5, yearly = false, threshold = 5)
    private val critic = Unlock("critic", 1, 1, yearly = false, threshold = 1)
    private fun old(key: String, level: Int = 1) = Unlock(key, level, 3, yearly = false, threshold = 1, backfilled = true)
    private val felt = mutableListOf<HapticFeedbackType>()
    private val feel = object : HapticFeedback {
        override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
            felt += hapticFeedbackType
        }
    }

    private fun show(vararg unlocks: Unlock) {
        service.unseen = unlocks.toList()
        shows {
            CompositionLocalProvider(LocalHapticFeedback provides feel) {
                Text("The page")
                TrophyTeller(trophies, notes)
            }
        }
        checks()
    }

    private fun checks() {
        page.runOnIdle { trophies.check() }
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
        page.waitForIdle()
    }

    /** Long enough for what waits for a quiet moment, and for taps that count. */
    private fun passes(ms: Long = 1_000) {
        page.mainClock.advanceTimeBy(ms)
        page.waitForIdle()
    }

    private fun focus(has: Boolean) = page.runOnUiThread {
        ReflectionHelpers.callInstanceMethod<Unit>(page.activity.window.decorView.viewTreeObserver, "dispatchOnWindowFocusChange", from(Boolean::class.java, has))
    }

    private val open get() = has(isDialog())

    @Test fun `it says what you earned, and the next one after it`() {
        show(worm, critic)
        appears("ACHIEVEMENT UNLOCKED")
        assertTrue("one stop for TalkBack", has(hasText("ACHIEVEMENT UNLOCKED") and hasText("Bookworm, Level 2") and hasText("Finish 5 books")))
        page.everyTargetIsBigEnough()
        passes()
        button("Next").performClick()
        appears("Write your first review")
        passes()
        assertEquals("it's felt for each", listOf(HapticFeedbackType.Confirm, HapticFeedbackType.Confirm), felt)
        button("Nice").performClick()
        until { !open }
        assertEquals(1, service.asked.count { it == "trophiesSeen" })
        assertTrue(has(hasText("The page")))
    }

    @Test fun `what you had earned before comes in one card, each achievement once`() {
        show(old("bookworm", 1), old("bookworm", 2), old("critic"), old("explorer"), old("night_owl"))
        appears("You've earned 4 achievements")
        assertTrue(has(says("Book Worms now has achievements, and your reading so far already counts. Find them on your profile.")))
        passes()
        button("Nice").performClick()
        until { !open }
    }

    @Test fun `a note with Undo is still there after it`() {
        show(worm)
        val note = CoroutineScope(Dispatchers.Main).launch { notes.run() }
        notes.show("Finished. Nice one!", undo = {})
        appears("ACHIEVEMENT UNLOCKED")
        passes()
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(20))
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        button("Nice").performClick()
        until { !open }
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(8))
        assertEquals(null, notes.now.value)
        note.cancel()
    }

    @Test fun `just one says so`() {
        show(old("bookworm"))
        appears("You've earned 1 achievement")
        assertFalse(has(says("1 achievements")))
    }

    @Test fun `a second tap doesn't close the next one unseen`() {
        show(worm, critic)
        appears("Bookworm, Level 2")
        passes()
        page.mainClock.autoAdvance = false
        button("Next").performClick()
        page.mainClock.advanceTimeByFrame()
        button("Nice").performClick()
        page.mainClock.autoAdvance = true
        passes()
        assertTrue(has(hasText("Write your first review")))
        button("Nice").performClick()
        until { !open }
    }

    @Test fun `a tap beside it closes it, and one on it doesn't`() {
        show(worm)
        appears("Bookworm, Level 2")
        passes()
        page.onNode(hasText("Bookworm, Level 2")).performTouchInput { click(center) }
        passes()
        assertTrue(open)
        page.onNode(isDialog()).performTouchInput { click(Offset(20f, 20f)) }
        until { !open }
    }

    @Test fun `Back closes it`() {
        show(worm)
        appears("Bookworm, Level 2")
        passes()
        Espresso.pressBack()
        until { !open }
        assertEquals(1, service.asked.count { it == "trophiesSeen" })
    }

    @Test fun `it waits for what lies over the page`() {
        shows { TrophyTeller(trophies, notes) }
        page.waitForIdle()
        focus(false)
        service.unseen = listOf(worm)
        checks()
        passes(5_000)
        assertFalse(open)
        focus(true)
        appears("Bookworm, Level 2")
    }

    @Test fun `it waits until nobody types`() {
        shows {
            // As the pages do, which know of the keyboard before there's a card.
            Spacer(Modifier.imePadding())
            TrophyTeller(trophies, notes)
        }
        page.waitForIdle()
        page.keyboard(300)
        service.unseen = listOf(worm)
        checks()
        passes(5_000)
        assertFalse(open)
        page.keyboard(0)
        appears("Bookworm, Level 2")
    }

    @Test fun `it waits until the stamp for a finished book has played`() {
        notes.play(FinishMoment.Stamp, "2026-12-31")
        show(worm)
        passes(5_000)
        assertFalse(open)
        page.runOnIdle { notes.played() }
        appears("Bookworm, Level 2")
    }

    @Test fun `it's still there when the phone turns, and isn't felt again`() {
        show(worm)
        appears("Bookworm, Level 2")
        passes()
        turn.emulateSavedInstanceStateRestore()
        appears("Bookworm, Level 2")
        passes()
        assertEquals(1, felt.size)
    }

    @Test fun `with the phone's animations off the stamp doesn't fall or turn`() {
        Settings.Global.putFloat(page.activity.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 0f)
        show(worm)
        appears("Bookworm, Level 2")
        passes()
        button("Nice").performClick()
        until { !open }
    }

    @Config(qualifiers = "w891dp-h411dp-land-xhdpi", fontScale = 2f)
    @Test fun `with no room for all of it, it scrolls`() {
        show(old("bookworm"), old("critic"))
        appears("You've earned 2 achievements")
        passes()
        button("Nice").performScrollTo().assertIsDisplayed().performClick()
        until { !open }
    }
}
