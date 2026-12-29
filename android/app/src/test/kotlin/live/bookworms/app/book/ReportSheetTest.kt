package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ReportSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private var open by mutableStateOf(true)
    private val sent = mutableListOf<Pair<ReportReason, String>>()
    private var answer: Outcome = Outcome.Saved

    private fun show() {
        page.setContent {
            BookWormsTheme {
                if (open) ReportSheet("Report review", { reason, details -> sent += reason to details; answer }) { open = false }
            }
        }
        appears("What's wrong?")
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))

    @Test fun `a reason, then it's sent and says thanks`() {
        show()
        button("Send report").performScrollTo().assertIsNotEnabled()
        page.onNode(isSelectable() and hasText("Hate speech")).performScrollTo().performClick()
        page.onNode(hasSetTextAction()).performScrollTo().performTextInput("The last line")
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
        page.onNodeWithText("We'll take a look. You can also block someone from their profile.").assertExists()
        assertEquals(listOf(ReportReason.Hate to "The last line"), sent)
        page.onNodeWithContentDescription("Cancel").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); !open }
    }

    @Test fun `when it isn't sent it can be tried again`() {
        answer = Outcome.Failed("Couldn't send the report. Try again.")
        show()
        page.onNode(isSelectable() and hasText("Spam")).performScrollTo().performClick()
        button("Send report").performScrollTo().performClick()
        appears("Couldn't send the report. Try again.")
        page.onNode(isSelectable() and hasText("Spam")).assertIsSelected()
        answer = Outcome.Saved
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
    }

    @Test fun `every target takes a finger`() {
        show()
        page.everyTargetIsBigEnough()
    }
}
