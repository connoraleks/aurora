package live.bookworms.app.log

import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityOptionsCompat
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.NewLog
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.usage.Counted
import live.bookworms.rules.Screen
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class LogSheetTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply { books = listOf(row("Piranesi", percent = 41.0, id = "c1").copy(format = "physical", totalPages = 272)) }
    private val notes = Notes()
    private val counted = Counted(Screen.Book)
    private val shelf = ShelfModel(service, copiesHere(), ME)
    private val actions = BookActions(service, shelf, notes, timed = { ended += it }, counts = counted) { "2026-12-29" }
    private var open by mutableStateOf(true)
    private val ended = mutableListOf<String>()
    private val turns by lazy { StateRestorationTester(page) }

    private fun show(timed: Timed? = null) {
        turns.setContent {
            CompositionLocalProvider(LocalActivityResultRegistryOwner provides photos, LocalPictureReader provides reader) {
                BookWormsTheme { if (open) LogSheet(service.books[0], { service.chapters("book-c1") }, actions, { open = false }, timed) }
            }
        }
        page.waitUntil(5_000) { page.onAllNodes(hasText("Log progress")).fetchSemanticsNodes().isNotEmpty() }
        page.waitForIdle()
    }

    /** The phone's own photo picker: [picked] is what's tapped there, or null to leave it. */
    private var picked: Uri? = Uri.parse("content://photos/1")
    private val photos = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                assertEquals(ActivityResultContracts.PickVisualMedia.ImageOnly, (input as PickVisualMediaRequest).mediaType)
                dispatchResult(requestCode, picked)
            }
        }
    }
    private val asked = mutableListOf<Uri>()
    private var words = CompletableDeferred<PictureText>()
    private var stopped = false
    private val reader = PictureReader { picture ->
        asked += picture
        try {
            words.await()
        } catch (e: CancellationException) {
            stopped = true
            throw e
        }
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun choice(name: String) = page.onNode(isSelectable() and hasText(name))
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun closes() = page.waitUntil(5_000) { page.waitForIdle(); !open }
    private fun back() {
        page.runOnUiThread { androidx.test.espresso.Espresso.pressBackUnconditionally() }
        page.waitForIdle()
    }

    @Test fun `a page takes the number and Save`() {
        show()
        page.onNodeWithText("You were on page 112. Type the page you're on now, or add to it.").assertIsDisplayed()
        field("Page you're on").performTextInput("136")
        page.onNodeWithText("Saves as 50%").performScrollTo().assertIsDisplayed()
        button("Save").performClick()
        closes()
        assertEquals(listOf(NewLog("physical", 50.0, page = 136)), service.logged)
        assertEquals("Nothing was timed", emptyList<String>(), ended)
        assertEquals(listOf("Progress.logged · physical · page · book page · false"), counted.signals)
        assertNull("A log says nothing, as on the iPhone", notes.now.value)
    }

    // A screenshot of the player

    private fun listening() {
        service.books = listOf(service.books[0].copy(format = "audiobook", totalSeconds = 36_300))
        show()
    }

    @Test fun `a screenshot fills in the time, and you save it`() {
        listening()
        page.onNodeWithText("A screenshot of the Audible player. It's read on your phone, not uploaded.").assertIsDisplayed()
        button("Fill in from a screenshot").performClick()
        appears("Reading screenshot…")
        page.onNodeWithText("Reading screenshot…").assertIsNotEnabled().performClick()
        assertEquals("Once", listOf(picked), asked)
        words.complete(PictureText.Words("Chapter 12\n14:03\t4h 20m left\t-22:09\n1.5x"))
        appears("Read Chapter 12 · 14:03 in · 4h 20m left at 1.5×. Check it, then save.")
        field("Time left").assertTextContains("6:30")
        button("Fill in from a screenshot").assertIsEnabled()
        button("Save").performClick()
        closes()
        assertEquals(12_900, service.logged.single().positionSeconds)
        assertEquals(listOf("Progress.logged · audiobook · left · screenshot · false"), counted.signals)
    }

    @Test fun `only for listening`() {
        show()
        page.onNodeWithText("Fill in from a screenshot").assertDoesNotExist()
        choice("Audiobook").performClick()
        page.onNodeWithText("Fill in from a screenshot").assertExists()
    }

    @Test fun `leaving the photos changes nothing`() {
        picked = null
        listening()
        button("Fill in from a screenshot").performClick()
        page.waitForIdle()
        button("Fill in from a screenshot").assertIsEnabled()
        assertEquals(emptyList<Uri>(), asked)
    }

    @Test fun `it goes on reading while the phone turns`() {
        listening()
        button("Fill in from a screenshot").performClick()
        appears("Reading screenshot…")
        turns.emulateSavedInstanceStateRestore()
        appears("Reading screenshot…")
        words.complete(PictureText.Unopened)
        appears("Couldn't open that picture.")
        turns.emulateSavedInstanceStateRestore()
        appears("Couldn't open that picture.")
        assertEquals(1, asked.size)
    }

    @Test fun `closing the sheet stops the reading`() {
        listening()
        button("Fill in from a screenshot").performClick()
        appears("Reading screenshot…")
        named("Cancel").performClick()
        closes()
        page.waitUntil(5_000) { stopped }
        words = CompletableDeferred()
        open = true
        appears("Fill in from a screenshot")
    }

    @Test fun `ten pages on, for TalkBack too`() {
        show()
        named("Add 10 pages").performClick()
        button("Save").performClick()
        closes()
        assertEquals(122, service.logged.single().page)
    }

    @Test fun `what's missing is told where it is, and nothing is saved`() {
        show()
        button("Save").performClick()
        page.onNodeWithText("Enter the page you're on.").assertIsDisplayed()
        assertEquals(emptyList<NewLog>(), service.logged)
        field("Page you're on").performTextInput("1")
        page.onNodeWithText("Enter the page you're on.").assertDoesNotExist()
    }

    @Test fun `without a format Save asks`() {
        service.books = listOf(service.books[0].copy(format = null))
        show()
        button("Save").performClick()
        page.onNodeWithText("Pick Paper, Ebook or Audiobook first.").assertIsDisplayed()
        choice("Ebook").performClick()
        choice("Percent").assertIsSelected()
        field("Percent read").performTextReplacement("60")
        button("Save").performClick()
        closes()
        assertEquals(NewLog("ebook", 60.0, copy = NewLog.Copy()), service.logged.single())
    }

    @Test fun `a second tap on Save does nothing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("saveLog")) answer.await() }
        show()
        field("Page you're on").performTextInput("136")
        button("Save").performClick()
        page.waitForIdle()
        button("Save").assertDoesNotExist()
        page.onNode(hasText("I finished the book")).performScrollTo().performClick()
        answer.complete(Unit)
        closes()
        assertEquals(1, service.logged.size)
    }

    @Test fun `without a connection everything typed stays, and it says why`() {
        service.before = { if (it.startsWith("saveLog") || it.startsWith("log")) throw BackendError(null, "offline", "") }
        show()
        field("Page you're on").performTextInput("136")
        field("Add a note (optional)").performScrollTo().performTextInput("The albatross!")
        button("Save").performClick()
        appears("Couldn't save. You're offline. Check your connection and try again.")
        page.onNodeWithText("Couldn't save. You're offline. Check your connection and try again.").assertIsDisplayed()
        page.onNode(hasSetTextAction() and hasText("136")).assertExists()
        page.onNode(hasSetTextAction() and hasText("The albatross!")).assertExists()
        assertTrue(open)
        service.before = {}
        button("Save").performClick()
        closes()
        assertEquals(1, service.logged.size)
    }

    @Test fun `saved, but the answer got lost`() {
        service.now = "2027-01-01T10:00:00Z"
        service.after = { if (it.startsWith("saveLog")) throw BackendError(null, "timeout", "") }
        show()
        field("Page you're on").performTextInput("136")
        button("Save").performClick()
        closes()
        assertEquals("Written once", 1, service.logged.size)
    }

    @Test fun `finished needs no page`() {
        show()
        field("Time read, in minutes").performScrollTo().performTextInput("30")
        button("I finished the book").performScrollTo().performClick()
        closes()
        assertEquals(NewLog("physical", 100.0, minutes = 30), service.logged.single())
        assertEquals("Finished. Nice one!", notes.now.value?.text)
    }

    @Test fun `a finished book isn't finished again`() {
        service.books = listOf(service.books[0].copy(status = "finished"))
        show()
        page.onNodeWithText("I finished the book").assertDoesNotExist()
    }

    // Leaving

    @Test fun `closing asks when a note would be lost`() {
        show()
        field("Add a note (optional)").performScrollTo().performTextInput("Oh no")
        named("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Keep writing").performClick()
        page.waitForIdle()
        assertTrue(open)
        page.onNode(hasSetTextAction() and hasText("Oh no")).assertExists()
        back()
        appears("Discard what you wrote?")
        button("Discard").performClick()
        closes()
        assertEquals(emptyList<NewLog>(), service.logged)
    }

    @Test fun `a number alone closes at once`() {
        show()
        field("Page you're on").performTextInput("136")
        back()
        closes()
    }

    @Test fun `closed while it was saving, a failure is still told`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("saveLog")) { answer.await(); throw BackendError(500, "", "") } }
        show()
        field("Page you're on").performTextInput("136")
        button("Save").performClick()
        named("Cancel").performClick()
        closes()
        answer.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); notes.now.value != null }
        assertEquals("Couldn't save. Something went wrong on our end. Try again in a moment.", notes.now.value?.text)
    }

    private fun closedWhileSaving(): CompletableDeferred<Unit> {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("saveLog")) answer.await() }
        show()
        field("Page you're on").performTextInput("136")
        button("Save").performClick()
        named("Cancel").performClick()
        closes()
        open = true
        appears("Log progress")
        return answer
    }

    @Test fun `opened again while it was saving, it goes once it's saved`() {
        val answer = closedWhileSaving()
        answer.complete(Unit)
        closes()
        assertEquals(1, service.logged.size)
    }

    @Test fun `opened again while it was saving, a new note stays`() {
        val answer = closedWhileSaving()
        field("Add a note (optional)").performScrollTo().performTextInput("And another thing")
        answer.complete(Unit)
        appears("Save")
        assertTrue(open)
        page.onNode(hasSetTextAction() and hasText("And another thing")).assertExists()
    }

    @Test fun `opened again while it was saving, a failure is told there`() {
        val answer = closedWhileSaving()
        answer.completeExceptionally(BackendError(500, "", ""))
        appears("Couldn't save. Something went wrong on our end. Try again in a moment.")
        assertNull(notes.now.value)
    }

    @Test fun `what was typed is there after the phone turns`() {
        show()
        field("Page you're on").performTextInput("136")
        choice("Percent").performClick()
        choice("Page").performClick()
        turns.emulateSavedInstanceStateRestore()
        page.waitForIdle()
        page.onNode(hasSetTextAction() and hasText("136")).assertExists()
        assertEquals(emptyList<NewLog>(), service.logged)
    }

    // Other ways

    @Test fun `an audiobook asks for the time, and a chapter`() {
        service.books = listOf(service.books[0].copy(format = "audiobook", totalSeconds = 36_000))
        service.chapters = ChapterLists(text = listOf(TextChapter("One", 0.0), TextChapter("Two", 40.0), TextChapter("Three", 70.0)))
        show()
        choice("Time left").assertIsSelected()
        field("Time left").performTextInput("5:00")
        page.onNodeWithText("Saves as 50% · Chapter Two").performScrollTo().assertIsDisplayed()
        choice("Chapter").performScrollTo().performClick()
        named("Chapter: Chapter Two").performClick()
        page.waitForIdle()
        choice("Chapter Three").performClick()
        page.waitForIdle()
        named("Chapter: Chapter Three").assertExists()
        choice("in").assertIsSelected()
        field("Time in the chapter").performTextInput("10:00")
        field("Chapter length").performTextInput("20:00")
        button("Save").performClick()
        closes()
        assertEquals("audiobook" to 85.0, service.logged.single().run { format to percent })
    }

    @Test fun `the slider moves by TalkBack and writes the number`() {
        service.books = listOf(service.books[0].copy(format = "ebook"))
        show()
        val slider = page.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo) and hasContentDescription("Percent read"))
        assertEquals(ProgressBarRangeInfo(41f, 0f..100f), slider.fetchSemanticsNode().config[SemanticsProperties.ProgressBarRangeInfo])
        slider.performSemanticsAction(SemanticsActions.SetProgress) { move -> assertTrue(move(64f)) }
        page.onNode(hasSetTextAction() and hasText("64")).assertExists()
    }

    @Test fun `the timer's minutes are there, with what it says`() {
        show(Timed(25))
        page.onNode(hasSetTextAction() and hasText("25")).performScrollTo().assertIsDisplayed()
        page.onNodeWithText("Saving ends the timer. Change the time if you stepped away.").performScrollTo().assertIsDisplayed()
        field("Page you're on").performScrollTo().performTextInput("136")
        button("Save").performClick()
        closes()
        assertEquals(25, service.logged.single().minutes)
        assertEquals("Saving ends the timer", listOf("c1"), ended)
    }

    @Test fun `finishing ends the timer too`() {
        show(Timed(25))
        button("I finished the book").performScrollTo().performClick()
        closes()
        assertEquals(25, service.logged.single().minutes)
        assertEquals(listOf("c1"), ended)
    }

    @Test fun `a log that didn't save leaves the timer`() {
        service.before = { if (it.startsWith("saveLog")) throw BackendError(500, "", "") }
        show(Timed(25))
        button("I finished the book").performScrollTo().performClick()
        appears("Couldn't save. Something went wrong on our end. Try again in a moment.")
        assertEquals(emptyList<String>(), ended)
    }

    // How it stands

    @Test @Config(qualifiers = "w360dp-h340dp-xhdpi", fontScale = 2f) // What a 640 high phone has left over the keyboard.
    fun `Save stays in view over the keyboard at double text`() {
        show()
        field("Add a note (optional)").performScrollTo()
        button("Save").assertIsDisplayed()
        assertTrue(button("Save").getUnclippedBoundsInRoot().run { top >= 0.dp && bottom <= 340.dp })
    }

    @Test @Config(fontScale = 2f)
    fun `everything can be tapped at double text`() {
        show()
        page.everyTargetIsBigEnough()
        choice("Percent").performClick()
        page.everyTargetIsBigEnough()
    }

    @Test fun `everything can be tapped`() {
        show()
        page.everyTargetIsBigEnough()
    }

    // A book without chapters

    private fun byChapter() {
        show()
        choice("Chapter").performScrollTo().performClick()
    }

    private val editions = List(6) { AudibleEdition("A$it", "Piranesi $it", listOf("Susanna Clarke"), emptyList(), 25_080) }

    @Test fun `Audible is asked at once, and one tap fills the chapters in`() {
        service.editions = editions
        service.after = { if (it == "useAudible book-c1 A1") service.chapters = ChapterLists(text = listOf(TextChapter("One", 0.0), TextChapter("Two", 40.0))) }
        byChapter()
        appears("Piranesi 3")
        page.onNodeWithText("Piranesi 4").assertDoesNotExist()
        assertEquals(1, service.asked.count { it == "findAudible book-c1 Piranesi Ana Writer" })
        named("Use this: Piranesi 1").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Chapter: Chapter Two")).fetchSemanticsNodes().isNotEmpty() }
        button("Save").performClick()
        closes()
        assertEquals("Chapter Two", service.logged.single().chapter)
    }

    @Test fun `with no match there's another search, and typing them in`() {
        byChapter()
        appears("Audible has no match by that title. Search differently, or type the chapters in.")
        button("Search Audible differently").performScrollTo().performClick()
        appears("Audiobook chapters")
        page.onAllNodes(hasContentDescription("Cancel")).onLast().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Audiobook chapters")).fetchSemanticsNodes().isEmpty() }
        button("Type the chapters in").performScrollTo().performClick()
        appears("Chapter lists")
        service.after = { if (it.startsWith("saveChapters")) service.chapters = ChapterLists(text = listOf(TextChapter("One", 0.0))) }
        field("The book's chapters").performTextInput("One")
        page.onAllNodes(hasClickAction() and hasText("Save")).onLast().performClick()
        appears("Saved 1 chapter.")
        page.onAllNodes(hasContentDescription("Cancel")).onLast().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Chapter: Chapter One")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `without a connection it doesn't claim there are none`() {
        service.before = { if (it.startsWith("chapters")) throw BackendError(null, "", "") }
        byChapter()
        appears("Couldn't load the chapters.")
        page.onNodeWithText("No chapter list yet").assertDoesNotExist()
        service.before = {}
        service.chapters = ChapterLists(text = listOf(TextChapter("One", 0.0)))
        button("Try again").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Chapter: Chapter One")).fetchSemanticsNodes().isNotEmpty() }
        assertTrue(service.asked.none { it.startsWith("findAudible") })
    }
}
