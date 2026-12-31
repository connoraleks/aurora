package live.bookworms.app.design

import androidx.activity.ComponentActivity
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import live.bookworms.rules.ColorMath
import live.bookworms.rules.colorName
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ColorSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private var color by mutableStateOf("#2f6f73")
    private val picked = mutableListOf<String>()
    private var open by mutableStateOf(true)
    private val turn = StateRestorationTester(page)

    private fun show(start: String = "#2f6f73") {
        color = start
        turn.setContent {
            BookWormsTheme {
                ColorRow("Backdrop", color) {}
                if (open) ColorSheet("Backdrop", color, { picked += it; color = it }, { open = false }) { Text("A sample") }
            }
        }
        page.waitForIdle()
    }

    private fun slider(name: String) = page.onNode(hasContentDescription(name) and SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo))
    private fun slide(name: String, to: Float) = slider(name).performScrollTo().performSemanticsAction(SemanticsActions.SetProgress) { it(to) }
    private fun at(name: String) = slider(name).fetchSemanticsNode().config[SemanticsProperties.ProgressBarRangeInfo].current
    private fun says(name: String) = slider(name).fetchSemanticsNode().config[SemanticsProperties.StateDescription]
    private val field get() = page.onNode(hasSetTextAction())
    private fun number(shown: String) = page.onNode(hasSetTextAction() and hasText(shown)).assertExists()

    @Test fun `each slider changes the color as it moves`() {
        show()
        slide("Hue", 0f)
        assertEquals("#732f2f", picked.last())
        number("732F2F")
        slide("Saturation", 1f)
        assertEquals("#730000", picked.last())
        slide("Brightness", 1f)
        assertEquals("#ff0000", picked.last())
    }

    @Test fun `the sliders say the color's name`() {
        show()
        assertEquals("Dark teal", says("Hue"))
        assertEquals("59%, Dark teal", says("Saturation"))
        assertEquals("45%, Dark teal", says("Brightness"))
    }

    @Test fun `a color can be typed or pasted, once it's whole`() {
        show("#e53935")
        field.performTextReplacement("2F6F7")
        assertEquals(emptyList<String>(), picked)
        field.performTextInput("3")
        page.waitForIdle()
        assertEquals(listOf("#2f6f73"), picked)
        assertEquals(183.5f, at("Hue"), 1f)
        field.performTextReplacement("#5B8DEF")
        page.waitForIdle()
        assertEquals("#5b8def", picked.last())
        number("5B8DEF")
    }

    @Test fun `what's no color can't be typed`() {
        show()
        field.performTextReplacement("teal")
        number("2F6F73")
        field.performTextReplacement("2F6F7300")
        number("2F6F73")
        assertEquals(emptyList<String>(), picked)
    }

    @Test fun `a ready color is picked, and each has a name of its own`() {
        show()
        page.onNode(hasContentDescription("Red") and hasClickAction()).performScrollTo().performClick()
        assertEquals("#e53935", picked.last())
        page.onNode(hasContentDescription("Red") and hasClickAction()).assertIsSelected()
        assertEquals(12, readyColors.size)
        assertEquals(12, readyColors.map(::colorName).distinct().size)
    }

    @Test fun `a tap on the color that already shows picks it, because a ready-made theme may show it`() {
        show("#e53935")
        page.onNode(hasContentDescription("Red") and hasClickAction()).performScrollTo().performClick()
        assertEquals(listOf("#e53935"), picked)
    }

    @Test fun `black, white and gray keep the hue you had`() {
        show()
        val hue = at("Hue")
        slide("Brightness", 0f)
        assertEquals("#000000", picked.last())
        assertEquals(hue, at("Hue"), 0.01f)
        slide("Brightness", ColorMath.toHsv(ColorMath.rgb("#2f6f73")).v.toFloat())
        assertEquals("#2f6f73", picked.last())
        slide("Saturation", 0f)
        assertEquals(hue, at("Hue"), 0.01f)
        slide("Saturation", 1f)
        assertTrue("teal again", "teal" in colorName(picked.last()).lowercase())
    }

    @Test fun `what's half typed and the hue of a gray are still there after a turn`() {
        show()
        slide("Saturation", 0f)
        val hue = at("Hue")
        field.performTextReplacement("12")
        turn.emulateSavedInstanceStateRestore()
        page.waitForIdle()
        number("12")
        assertEquals(hue, at("Hue"), 0.01f)
    }

    @Test fun `the row says what it's about and the color's name, and the sheet closes`() {
        show()
        page.onNode(hasText("Backdrop") and hasClickAction() and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Dark teal")).assertExists()
        page.onNode(hasContentDescription("Close")).performClick()
        page.waitUntil(5_000) { !open }
    }
}
