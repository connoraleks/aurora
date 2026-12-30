package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ME
import live.bookworms.app.data.NewQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Outcome
import live.bookworms.rules.QuotePlace
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class QuoteSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val lists = ChapterLists(listOf(TextChapter("Statues", 0.0), TextChapter("Tides", 40.0), TextChapter("The Other", 70.0)))
    private val mine = SavedQuote("q1", ME, "The House is valuable.", "Yes", 62.0, "Tides", mine = true)
    private var open by mutableStateOf(true)
    private val saved = mutableListOf<NewQuote>()
    private var comes: suspend () -> Outcome = { Outcome.Saved }
    private val turns by lazy { StateRestorationTester(page) }

    private fun show(quote: SavedQuote? = null, pages: Int? = 272, start: Double? = 41.0, chapters: suspend () -> ChapterLists = { lists }) {
        val said = if (quote == null) "Save a quote" else "Edit quote"
        turns.setContent {
            BookWormsTheme {
                if (open) QuoteSheet(quote, "Piranesi", pages, start, chapters, { saved += it; comes() }, {}, { open = false })
            }
        }
        appears(said)
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun has(words: String) = page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); has(words) }
    private fun closes() = page.waitUntil(5_000) { page.waitForIdle(); !open }
    private fun chapter(name: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Chapter: $name")).fetchSemanticsNodes().isNotEmpty() }
    private fun save() = button("Save").performClick()

    @Test fun `a new one is saved where you are`() {
        show()
        chapter("Tides")
        page.onNode(hasText("Piranesi")).assertIsDisplayed()
        page.onNode(hasText("0 / 1,000")).assertIsDisplayed()
        page.onNode(hasText("Reading on paper? Many keyboards, like Gboard, can scan the passage with the camera.")).assertIsDisplayed()
        button("Save").assertIsNotEnabled()
        field("The passage").performTextInput("“Beware.”")
        page.waitForIdle()
        page.onNode(hasText("7 / 1,000")).assertIsDisplayed()
        page.onNode(hasText("Reading on paper?", substring = true)).assertDoesNotExist()
        field("Page").assertTextContains("112")
        field("Percent of the way through").assertTextContains("41")
        field("Add a note (optional)").performScrollTo().performTextInput("Oh")
        page.onNode(hasText("Friends who haven't read that far won't be shown it.")).assertExists()
        page.everyTargetIsBigEnough()
        save()
        closes()
        assertEquals(listOf(NewQuote("Beware.", "Oh", QuotePlace(41.0, "Tides"), onlyMe = false)), saved)
    }

    @Test fun `the page, the percent and the chapter keep each other in step`() {
        show()
        chapter("Tides")
        field("The passage").performTextInput("x")
        field("Page").performScrollTo().performTextReplacement("21x4")
        page.waitForIdle()
        field("Page").assertTextContains("214")
        field("Percent of the way through").assertTextContains("78.7")
        chapter("The Other")
        named("Chapter: The Other").performScrollTo().performClick()
        appears("No chapter")
        button("Statues").performClick()
        chapter("Statues")
        field("Percent of the way through").assertTextContains("40")
        named("Chapter: Statues").performClick()
        appears("No chapter")
        button("No chapter").performClick()
        chapter("No chapter")
        save()
        closes()
        assertEquals(QuotePlace(40.0, null), saved.single().place)
    }

    @Test fun `without chapters or a length it's the percent`() {
        show(pages = null, start = null, chapters = { throw BackendError(null, "offline", "Offline") })
        field("The passage").performTextInput("x")
        page.waitForIdle()
        page.onNode(hasContentDescription("Chapter", substring = true)).assertDoesNotExist()
        page.onNode(hasSetTextAction() and hasText("Page")).assertDoesNotExist()
        save()
        appears("Say where in the book it is, so it stays hidden from friends who haven't got there. Or keep it to Only me.")
        assertEquals(emptyList<NewQuote>(), saved)
        page.onNode(hasText("People who can see your library see it.")).assertExists()
        page.onNode(isToggleable() and hasText("Only me")).performScrollTo().performClick()
        appears("Nobody else sees this quote.")
        page.onNode(hasText("Say where in the book", substring = true)).assertDoesNotExist()
        save()
        closes()
        assertEquals(NewQuote("x", null, QuotePlace(null, null), onlyMe = true), saved.single())
    }

    @Test fun `one that's too long can't be saved`() {
        show()
        field("The passage").performTextInput("a".repeat(1_001))
        appears("1,001 / 1,000")
        button("Save").assertIsNotEnabled()
        field("The passage").performTextReplacement("a".repeat(1_000))
        appears("1,000 / 1,000")
        button("Save").assertIsEnabled()
    }

    @Test fun `a saved one is changed, and stays where it was`() {
        show(mine)
        chapter("Tides")
        page.onNode(hasText("Reading on paper?", substring = true)).assertDoesNotExist()
        field("The passage").performTextReplacement("The House is kind.")
        save()
        closes()
        assertEquals(listOf(NewQuote("The House is kind.", "Yes", QuotePlace(62.0, "Tides"), onlyMe = false)), saved)
    }

    @Test fun `closing asks when words would be lost`() {
        show()
        field("The passage").performTextInput("Beware.")
        named("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Keep writing").performClick()
        page.waitForIdle()
        assertTrue(open)
        named("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Discard").performClick()
        closes()
        assertEquals(emptyList<NewQuote>(), saved)
    }

    @Test fun `one that didn't save stays, and goes with the next Save`() {
        val answer = CompletableDeferred<Outcome>()
        comes = { answer.await() }
        show()
        field("The passage").performTextInput("Beware.")
        save()
        page.waitForIdle()
        answer.complete(Outcome.Failed("You're offline."))
        appears("You're offline.")
        field("The passage").assertTextContains("Beware.")
        comes = { Outcome.Saved }
        save()
        closes()
        assertEquals(2, saved.size)
    }

    @Test fun `all of it is there after the phone turns`() {
        show()
        chapter("Tides")
        field("The passage").performTextInput("Beware.")
        field("Percent of the way through").performScrollTo().performTextReplacement("72.5")
        field("Add a note (optional)").performScrollTo().performTextInput("Oh")
        page.onNode(isToggleable() and hasText("Only me")).performScrollTo().performClick()
        page.waitForIdle()
        turns.emulateSavedInstanceStateRestore()
        chapter("The Other")
        field("The passage").assertTextContains("Beware.")
        field("Percent of the way through").assertTextContains("72.5")
        page.onNode(isToggleable() and hasText("Only me")).performScrollTo().assertIsOn()
        save()
        closes()
        assertEquals(listOf(NewQuote("Beware.", "Oh", QuotePlace(72.5, "The Other"), onlyMe = true)), saved)
    }
}
