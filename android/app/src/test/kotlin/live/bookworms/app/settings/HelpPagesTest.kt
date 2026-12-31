package live.bookworms.app.settings

import android.content.ClipboardManager
import android.content.Intent
import android.os.Build
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Feedback
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.SettingsKey
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Telling us something, and what there is to know about Book Worms. */
class HelpPagesTest : OnSettings() {
    private val offline = BackendError(null, "offline", "")
    private val field get() = page.onNode(hasSetTextAction() and hasText("Your feedback"))
    private fun opened() = shadowOf(page.activity).nextStartedActivity

    private fun writing(words: String) {
        open()
        tap("Send feedback")
        appears("What were you trying to do, and what happened?")
        if (words.isNotEmpty()) field.performTextInput(words)
    }

    @Test fun `feedback goes with the version and the phone, and says thanks`() {
        writing("")
        button("Send").assertIsNotEnabled()
        assertEquals(Screen.SendFeedback, counted.screen)
        field.performTextInput("  The timer is hard to find.\n")
        button("Send").assertIsEnabled().performClick()
        appears("Thanks! We read every note.")
        goes("What were you trying to do")
        assertEquals("Feedback.sent", counted.signals.last())
        assertEquals(Screen.Settings, counted.screen)
        assertEquals(listOf(Feedback("The timer is hard to find.", "Settings", "0.1 (1)", "${Build.MODEL}, Android ${Build.VERSION.RELEASE}")), service.feedback.toList())
    }

    @Test fun `what can't be sent stays, and says where to write`() {
        service.before = { if (it == "sendFeedback") throw offline }
        writing("The timer is hard to find.")
        button("Send").performClick()
        appears("Couldn't send that. Try again, or email support@bookworms.live.")
        field.assertTextContains("The timer is hard to find.")
        service.before = {}
        button("Send").performClick()
        appears("Thanks!")
    }

    @Test fun `it's sent once, however often it's tapped`() {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it == "sendFeedback") held.await() }
        writing("Hello")
        button("Send").performClick()
        page.waitForIdle()
        page.onAllNodes(hasText("Send") and hasClickAction()).assertCountEquals(0)
        held.complete(Unit)
        appears("Thanks!")
        assertEquals(1, service.feedback.size)
    }

    @Test fun `what you wrote is asked about before it's lost, and stays while the phone turns`() {
        writing("Half a thought")
        turn.emulateSavedInstanceStateRestore()
        appears("What were you trying to do")
        field.assertTextContains("Half a thought")
        called("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Keep writing").performClick()
        field.assertTextContains("Half a thought")
        called("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Discard").performClick()
        goes("What were you trying to do")
        assertEquals(0, service.feedback.size)
    }

    @Test fun `it takes no more than the website does`() {
        writing("a".repeat(2_010))
        button("Send").performClick()
        appears("Thanks!")
        assertEquals(2_000, service.feedback.single().words.length)
    }

    @Test fun `each line about Book Worms leads where it says`() {
        open()
        for ((row, address) in listOf(
            "Book Worms on the web" to "https://bookworms.live",
            "Help and support" to "https://bookworms.live/support",
            "How it's paid for" to "https://bookworms.live/support#paid-for",
            "Terms of Use" to "https://bookworms.live/terms",
            "Privacy Policy" to "https://bookworms.live/privacy",
        )) {
            tap(row)
            assertEquals(address, opened().dataString)
        }
        tap("Contact support")
        opened().let {
            assertEquals(Intent.ACTION_SENDTO, it.action)
            assertEquals("mailto:support@bookworms.live", it.dataString)
        }
        page.onNode(hasText("Book Worms 0.1")).performScrollTo().assertIsDisplayed()
        page.onAllNodes(hasText("Reports inbox")).assertCountEquals(0)
    }

    @Test fun `a phone without an email app gets the address to paste`() {
        shadowOf(RuntimeEnvironment.getApplication()).checkActivities(true)
        open()
        tap("Contact support")
        appears("There's no email app here. The address is copied.")
        assertEquals("support@bookworms.live", page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text)
    }

    @Test fun `whoever runs Book Worms sees what waits`() {
        service.reports = 2
        open()
        appears("Reports inbox")
        button("Reports inbox").assertTextContains("2 waiting")
        tap("Reports inbox")
        assertEquals("https://bookworms.live/reports", opened().dataString)
    }

    @Test fun `and that nothing does`() {
        service.reports = 0
        open()
        appears("Reports inbox")
        button("Reports inbox").assertTextContains("All clear")
    }

    @Test fun `the credits name every source and lead to it`() {
        open()
        tap("Book data credits")
        appears("Book Worms doesn't have its own catalog.")
        heading("Book data").assertIsDisplayed()
        for ((name, address) in listOf(
            "Open Library" to "https://openlibrary.org", "Google Books" to "https://books.google.com", "Hardcover" to "https://hardcover.app",
            "Metron" to "https://metron.cloud", "Grand Comics Database" to "https://www.comics.org", "Audnexus" to "https://audnex.us",
        )) {
            tap(name)
            assertEquals(address, opened().dataString)
        }
    }

    @Test fun `all of it is there without a connection`() {
        service.before = { throw offline }
        places.open(SettingsKey)
        show()
        appears("Connect to see your settings.")
        tap("Send feedback")
        appears("What were you trying to do")
        field.performTextInput("Hello")
        button("Send").performClick()
        appears("Couldn't send that.")
    }

    @Test
    @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `everything to tap is big enough, also with the largest text`() {
        RuntimeEnvironment.setFontScale(2f)
        service.reports = 12
        writing("Hello")
        page.everyTargetIsBigEnough()
    }
}
