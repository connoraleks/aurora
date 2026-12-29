package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import java.io.File
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.Reviews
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
class ReviewSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply { books = listOf(row("Piranesi", "finished", 100.0, id = "c1")) }
    private val notes = Notes()
    private val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
    private val actions = BookActions(service, shelf, notes) { "2026-12-29" }
    private var open by mutableStateOf(true)
    private var removing = 0
    private val turns by lazy { StateRestorationTester(page) }

    private fun have(change: (ShelfRow) -> ShelfRow) {
        service.books = service.books.map(change)
    }

    private fun show() {
        val row = service.books[0]
        turns.setContent { BookWormsTheme { if (open) ReviewSheet(row, actions, { open = false }, removeBook = { removing++ }) } }
        appears("Moods")
    }

    private fun stars() = page.onNodeWithContentDescription("Rating")
    private fun gave(words: String) = stars().assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, words))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun words() = page.onNode(hasSetTextAction())
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun closes() = page.waitUntil(5_000) { page.waitForIdle(); !open }

    /** Taps the stars at a share of their width: 0.55 is the left half of the third. */
    private fun tap(at: Float) {
        stars().performScrollTo().performTouchInput { click(Offset(width * at, centerY)) }
        page.waitForIdle()
    }

    private fun saved() = service.books[0].run { CopyChange.Review(rating, review, reviewHasSpoilers, moods, pace) }

    @Test fun `stars, moods, a pace and words are saved together`() {
        show()
        gave("Not rated")
        tap(0.85f)
        gave("4.5 stars")
        button("tense").performScrollTo().performClick()
        button("dark").performScrollTo().performClick()
        page.onNodeWithText("Up to 5.").assertExists()
        page.onNode(isSelectable() and hasText("Fast")).performScrollTo().performClick()
        words().performScrollTo().performTextInput("  The tides!  ")
        page.onNode(isToggleable() and hasText("Contains spoilers")).performScrollTo().performClick()
        button("Save").performClick()
        closes()
        assertEquals(CopyChange.Review(9, "The tides!", true, listOf("dark", "tense"), "fast"), saved())
    }

    @Test fun `half a star by the left half, and the same tap clears`() {
        show()
        tap(0.45f)
        gave("2.5 stars")
        tap(0.55f)
        gave("3 stars")
        tap(0.55f)
        gave("Not rated")
    }

    @Test fun `TalkBack moves the stars half by half`() {
        show()
        gave("Not rated")
        stars().performSemanticsAction(SemanticsActions.SetProgress) { check(it(1f)) }
        gave("0.5 stars")
        stars().performSemanticsAction(SemanticsActions.SetProgress) { check(it(8f)) }
        gave("4 stars")
        stars().performSemanticsAction(SemanticsActions.SetProgress) { check(it(0f)) }
        gave("Not rated")
        assertEquals(8 + 1, stars().fetchSemanticsNode().config[SemanticsProperties.ProgressBarRangeInfo].steps)
    }

    @Test fun `a keyboard moves them too`() {
        show()
        stars().requestFocus()
        for (key in listOf(Key.DirectionRight, Key.DirectionRight, Key.DirectionRight, Key.DirectionLeft)) {
            stars().performKeyInput { pressKey(key) }
            page.waitForIdle()
        }
        gave("1 star")
    }

    @Test fun `a sixth mood has to wait`() {
        have { it.copy(moods = Reviews.MOODS.take(5)) }
        show()
        page.onNodeWithText(Reviews.MOODS_FULL).assertExists()
        button("tense").performScrollTo().assertIsNotEnabled()
        button("dark").performScrollTo().assertIsSelected().performClick()
        button("tense").assertIsEnabled()
    }

    @Test fun `spoilers without words are nobody's`() {
        have { it.copy(review = "Ends badly", reviewHasSpoilers = true) }
        show()
        words().performScrollTo().performTextClearance()
        button("Save").performClick()
        closes()
        assertEquals(CopyChange.Review(null, null, false, emptyList(), null), saved())
    }

    @Test fun `too long a review isn't cut, it says so`() {
        show()
        words().performScrollTo().performTextInput("a".repeat(5001))
        button("Save").performClick()
        appears("That's 5,001 characters. A review can have 5,000.")
        assertTrue(service.asked.none { it.startsWith("saveCopy") })
        words().performTextReplacement("a".repeat(5000))
        button("Save").performClick()
        closes()
        assertEquals(5000, service.books[0].review?.length)
    }

    @Test fun `when it doesn't save everything stays`() {
        service.before = { if (it.startsWith("saveCopy")) throw BackendError(null, "", "") }
        show()
        words().performScrollTo().performTextInput("The tides!")
        button("Save").performClick()
        appears("Couldn't save your review. You're offline. Check your connection and try again.")
        page.onNode(hasSetTextAction() and hasText("The tides!")).assertExists()
        service.before = {}
        button("Save").performClick()
        closes()
    }

    @Test fun `leaving with words typed asks first`() {
        show()
        words().performScrollTo().performTextInput("The tides!")
        page.onNodeWithContentDescription("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Keep writing").performClick()
        assertTrue(open)
    }

    @Test fun `what you picked is there after the phone turned`() {
        show()
        tap(0.85f)
        button("dark").performScrollTo().performClick()
        words().performScrollTo().performTextInput("The tides!")
        turns.emulateSavedInstanceStateRestore()
        gave("4.5 stars")
        button("dark").assertIsSelected()
        page.onNode(hasSetTextAction() and hasText("The tides!")).assertExists()
    }

    @Test fun `removing it asks, and takes all of it off`() {
        have { it.copy(rating = 8, moods = listOf("dark"), pace = "slow", review = "Yes", reviewHasSpoilers = true) }
        show()
        button("Remove rating and review").performScrollTo().performClick()
        appears("Remove your rating and review?")
        page.onNodeWithText("Your rating, moods, pace and review go. The book stays in your library unless you remove it too.").assertExists()
        button("Cancel").performClick()
        assertTrue(service.asked.none { it.startsWith("saveCopy") })
        button("Remove rating and review").performClick()
        page.waitForIdle()
        page.onAllNodes(hasClickAction() and hasText("Remove rating and review")).onLast().performClick()
        closes()
        assertEquals(CopyChange.Review.None, saved())
        assertEquals(0, removing)
    }

    @Test fun `a book you never read can go whole`() {
        have { it.copy(rating = 8) }
        show()
        button("Remove rating and review").performScrollTo().performClick()
        appears("Never read it? Remove the book")
        button("Never read it? Remove the book").performClick()
        closes()
        assertEquals(1, removing)
        assertTrue(service.asked.none { it.startsWith("saveCopy") })
    }

    @Test fun `with nothing saved there's nothing to remove`() {
        show()
        page.onNodeWithText("Remove rating and review").assertDoesNotExist()
    }
}
