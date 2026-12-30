package live.bookworms.app.design

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class NumberStepperTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private var value by mutableStateOf<Int?>(12)

    private fun show(range: IntRange = 1..1_000, step: Int = 1) = page.setContent {
        BookWormsTheme { GlassPanel(Modifier.padding(20.dp)) { NumberStepper("Books in 2026", value, range, step) { value = it } } }
    }

    private val less get() = page.onNode(hasContentDescription("Less, Books in 2026"))
    private val more get() = page.onNode(hasContentDescription("More, Books in 2026"))
    private val field get() = page.onNode(hasSetTextAction())
    private fun shows(number: String) = page.onNode(hasSetTextAction() and hasText(number)).assertExists()

    @Test fun `each press is a step, up to the ends`() {
        value = 6
        show(1..14, step = 5)
        more.performClick()
        assertEquals(11, value)
        shows("11")
        more.performClick()
        assertEquals(14, value)
        more.assertIsNotEnabled()
        repeat(3) { less.performClick() }
        assertEquals(1, value)
        less.assertIsNotEnabled()
        more.assertIsEnabled()
    }

    @Test fun `only digits can be typed, and nothing is no number`() {
        show()
        field.performTextReplacement("3a0.")
        page.waitForIdle()
        assertEquals(30, value)
        field.performTextClearance()
        page.waitForIdle()
        assertNull(value)
        less.assertIsNotEnabled()
        more.performClick()
        assertEquals(1, value)
        shows("1")
    }

    @Test fun `a number beyond the ends says how far it goes`() {
        show(20..1_000)
        page.onNodeWithText("Pick 20 or more.").assertExists()
        field.performTextReplacement("4000")
        page.waitForIdle()
        assertEquals(4_000, value)
        page.onNodeWithText("Pick 1,000 or fewer.").assertExists()
        shows("4,000")
        more.assertIsNotEnabled()
        less.performClick()
        assertEquals(1_000, value)
        page.onNodeWithText("Pick 1,000 or fewer.").assertDoesNotExist()
    }

    @Test fun `a long number stops being typed before it's too long to be one`() {
        show()
        field.performTextClearance()
        field.performTextInput("99999999999999")
        page.waitForIdle()
        assertEquals(1_000, value?.coerceAtMost(1_000))
    }

    @Test fun `it takes another number while it stands there`() {
        show()
        shows("12")
        value = 5_000
        page.waitForIdle()
        shows("5,000")
        assertEquals(5_000, value)
    }

    @Test fun `a digit typed while the one before it is still going out stays`() {
        lateinit var type: (AnnotatedString) -> Boolean
        page.setContent {
            // The next key comes before the number is told that the last one is in.
            DisposableEffect(value) {
                if (value == 3) assertTrue(type(AnnotatedString("30")))
                onDispose {}
            }
            BookWormsTheme { NumberStepper("Books in 2026", value, 1..1_000) { value = it } }
        }
        type = field.fetchSemanticsNode().config[SemanticsActions.SetText].action!!
        field.performTextReplacement("3")
        page.waitForIdle()
        shows("30")
        assertEquals(30, value)
    }

    @Test fun `everything on it is big enough`() {
        show()
        page.everyTargetIsBigEnough()
    }

    @Test fun `at the largest text the number still fits`() {
        RuntimeEnvironment.setFontScale(2f)
        value = 500_000
        show(1..500_000, 250)
        shows("500,000")
        page.everyTargetIsBigEnough()
    }
}
