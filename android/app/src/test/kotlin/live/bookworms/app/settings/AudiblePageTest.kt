package live.bookworms.app.settings

import android.content.Intent
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.performScrollTo
import java.io.File
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.AudibleKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** How to log from Audible. */
class AudiblePageTest : OnSettings() {
    @Test fun `Settings leads there`() {
        open()
        tap("Log Audible from a screenshot")
        appears("Not working?")
        assertEquals(AudibleKey, places.stack(places.tab).last())
        heading("Not working?").performScrollTo().assertIsDisplayed()
        page.onNode(hasContentDescription("Step 2. Take a screenshot.", substring = true)).assertExists()
    }

    @Test fun `the steps can be sent to a friend`() {
        places.open(AudibleKey)
        show()
        appears("Send these steps to a friend")
        tap("Send these steps to a friend")
        @Suppress("DEPRECATION")
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!
        assertEquals("Log Audible listening in Book Worms from a screenshot\nhttps://bookworms.live/audible", sent.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `it names what the app says, by the app's own words`() {
        val said = listOf("app/src/main/kotlin/live/bookworms/app/log/LogForm.kt", "app/src/main/kotlin/live/bookworms/app/log/PlayerPicture.kt", "rules/src/main/kotlin/live/bookworms/rules/PlayerFill.kt")
            .joinToString("\n") { File("..", it).readText() }
        for (words in AudibleSteps.PROBLEMS.map { it.first }) assertTrue(words, words in said)
        assertTrue("Fill in from a screenshot" in said && AudibleSteps.STEPS.any { "Fill in from a screenshot" in it })
    }

    @Test fun `every target is big enough, also with the largest text`() {
        RuntimeEnvironment.setFontScale(2f)
        places.open(AudibleKey)
        show()
        appears("Not working?")
        page.everyTargetIsBigEnough()
    }
}
