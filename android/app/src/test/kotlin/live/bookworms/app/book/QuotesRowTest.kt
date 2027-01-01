package live.bookworms.app.book

import android.content.ClipboardManager
import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookQuotes
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.goals.Goals
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.row
import live.bookworms.app.share.ForgetsFolders
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.timer.TimerModel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** The lines saved from a book, on its page. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class QuotesRowTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()
    @get:Rule val folders = ForgetsFolders()

    private val beware = SavedQuote("q1", ME, "Beware.", "A shiver", 12.0, "Statues", mine = true)
    private val secret = SavedQuote("q2", ME, "Hush.", visibility = "private", mine = true)
    private val anas = SavedQuote("q3", "u2", "Oh shit, the tide.", "Shit!", 10.0, username = "ana", displayName = "Ana")

    private val service = FakeBackend().apply {
        books = listOf(row("Piranesi", percent = 41.0, author = "Susanna Clarke", id = "c1"))
        book = BookRow("book-c1", "Piranesi", authors = listOf("Susanna Clarke"))
        details = BookDetails(pageCount = 272)
        clubsReading = listOf(ClubRead("cb1", "Night Owls", "current", "c1"))
    }
    private val notes = Notes()
    private val turns by lazy { StateRestorationTester(page) }

    private fun have(vararg quotes: SavedQuote, locked: Int = 0, next: Double? = null) {
        service.quotes = BookQuotes(quotes.toList(), locked, next)
    }

    private fun show() {
        val shelf = ShelfModel(service, copiesHere(), ME)
        val timer = TimerModel(service, notes) { Instant.parse(service.now) }
        val actions = BookActions(service, shelf, notes, timed = timer::logged) { "2026-12-29" }
        val adding = Adding(service, shelf, actions) { "2026-12-29" }
        val model = BookModel(service, shelf, "book-c1", notes = notes)
        val tags = TagStore(service, copiesHere(), ME)
        val goals = Goals(service, shelf, MyShelves(service, shelf.books, { shelf.refresh() }, copiesHere(), ME, notes), notes)
        val studio = PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copiesHere(), ME)
        turns.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { BookPage(model, actions, adding, timer, tags, goals, studio, crowdOf(service, notes), {}, {}, back = {}, leave = {}) } }
        }
        appears("Quotes")
    }

    /** The page with the row open. */
    private fun opened() {
        show()
        fold().inView().performClick()
        appears("Add a quote")
    }

    private fun there(words: String, inside: Boolean = false) = page.onAllNodes(hasText(words, substring = inside)).fetchSemanticsNodes().isNotEmpty()
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String, inside: Boolean = false) = until { there(words, inside) }
    private fun goes(words: String) = until { !there(words) }
    private fun fold() = page.onNode(hasClickAction() and hasText("Quotes"))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun says(words: String) = page.onNodeWithText(words).inView().assertIsDisplayed()

    private fun SemanticsNodeInteraction.inView(): SemanticsNodeInteraction {
        page.waitForIdle()
        var over = fetchSemanticsNode().parent
        while (over != null && SemanticsActions.ScrollBy !in over.config) over = over.parent
        return if (over == null) this else performScrollTo()
    }

    private fun offered(): List<String> {
        page.waitForIdle()
        return page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().mapNotNull { node -> node.config.getOrNull(SemanticsProperties.Text)?.joinToString("") { it.text } }
    }
    private fun menu(): List<String> {
        named("Quote options").inView().performClick()
        return offered()
    }
    private fun pick(name: String) {
        menu()
        button(name).performClick()
        page.waitForIdle()
    }
    private fun asked(what: String) = service.asked.filter { it.startsWith(what) }

    // Closed

    @Test fun `closed, it says how many you saved`() {
        have(beware, secret, anas)
        show()
        appears("2 saved")
        assertFalse(there("“Beware.”"))
    }

    @Test fun `without yours it counts your friends'`() {
        have(anas)
        show()
        appears("1 from friends")
    }

    @Test fun `with none it asks for the first`() {
        show()
        appears("Save a line you love")
        fold().inView().performClick()
        says("Keep the lines you love, from any copy. Type, paste or scan one here.")
        button("Add a quote").inView().assertIsDisplayed()
        assertFalse(there("FROM YOUR FRIENDS AND CLUBS"))
    }

    @Test fun `a book you don't have has quotes too`() {
        have(anas)
        service.books = emptyList()
        show()
        appears("1 from friends")
        assertFalse(there("Private"))
        fold().inView().performClick()
        appears("Add a quote")
        button("Add a quote").inView().performClick()
        appears("Save a quote")
        appears("0 / 1,000")
        field("Page").assertExists()
        field("Percent of the way through").assertTextContains("")
    }

    // Open

    @Test fun `yours come first, then your friends', then what waits`() {
        have(beware.copy(pinned = true), secret, anas, locked = 2, next = 61.0)
        opened()
        for (words in listOf("“Beware.”", "A shiver", "Statues · 12%", "Pinned", "“Hush.”", "Only me", "“Oh s•••, the tide.”", "S•••!", "Ana")) says(words)
        assertFalse("You have some", there("Keep the lines you love", inside = true))
        says("FROM YOUR FRIENDS AND CLUBS")
        says("2 quotes from further on, the next at 61%. Keep reading to unlock them.")
        page.everyTargetIsBigEnough()
        val tops = listOf("“Beware.”", "“Hush.”", "Add a quote", "“Oh s•••, the tide.”").map { page.onNodeWithText(it).fetchSemanticsNode().positionInRoot.y }
        assertEquals(tops.sorted(), tops)
    }

    @Test fun `one from a book you haven't begun waits for a tap`() {
        have(anas.copy(covered = true))
        opened()
        says("Ana")
        says("saved a quote. You haven't started this book.")
        assertFalse(there("tide", inside = true))
        assertTrue(page.onAllNodes(hasContentDescription("Quote options")).fetchSemanticsNodes().isEmpty())
        button("Tap to reveal").inView().performClick()
        appears("“Oh s•••, the tide.”")
        turns.emulateSavedInstanceStateRestore()
        appears("“Oh s•••, the tide.”")
    }

    @Test fun `when they don't come it says so, and asks again`() {
        service.before = { if (it.startsWith("quotes ")) throw BackendError(500, "", "") }
        have(beware)
        show()
        fold().inView().performClick()
        appears("Couldn't load the quotes.")
        assertFalse(there("Save a line you love"))
        service.before = {}
        button("Try again").inView().performClick()
        appears("“Beware.”")
        goes("Couldn't load the quotes.")
    }

    // What you can do with one

    @Test fun `what's offered for yours`() {
        have(beware)
        opened()
        assertEquals(listOf("Share", "Share as picture", "Copy", "Post to Night Owls", "Edit", "Pin to profile", "Delete"), menu())
    }

    @Test fun `one that's only yours isn't pinned, and one without a place isn't posted`() {
        have(secret)
        opened()
        assertEquals(listOf("Share", "Share as picture", "Copy", "Edit", "Delete"), menu())
    }

    @Test fun `a friend's can be shared and reported`() {
        have(anas)
        opened()
        assertEquals(listOf("Share", "Share as picture", "Copy", "Report"), menu())
        button("Report").performClick()
        appears("Report quote")
        page.onNode(isSelectable() and hasText("Spam")).performScrollTo().performClick()
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
        assertEquals(1, asked("reportQuote q3").size)
    }

    @Test fun `holding it opens the same menu`() {
        have(beware)
        opened()
        page.onNodeWithText("“Beware.”").inView().performTouchInput { longClick() }
        page.mainClock.advanceTimeBy(700)
        assertEquals("Share", offered().first())
    }

    @Test fun `it's shared with the book's page, and copied without`() {
        have(anas)
        opened()
        pick("Share")
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        assertEquals("“Oh shit, the tide.”\nSusanna Clarke, Piranesi\n\nhttps://bookworms.live/books/book-c1", sent?.getStringExtra(Intent.EXTRA_TEXT))
        pick("Copy")
        val copied = page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text
        assertEquals("“Oh shit, the tide.”\nSusanna Clarke, Piranesi", copied.toString())
    }

    @Test fun `it's drawn with the book it's from`() {
        have(beware)
        opened()
        pick("Share as picture")
        until { asked("picture").isNotEmpty() }
        assertTrue(asked("picture").single(), "Quote(body=Beware., title=Piranesi, author=Susanna Clarke," in asked("picture").single() && "bookId=book-c1" in asked("picture").single())
        turns.emulateSavedInstanceStateRestore()
        appears("Share as picture")
        named("Close").performClick()
        goes("Share as picture")
    }

    @Test fun `a new one starts where you are, and shows at once`() {
        opened()
        button("Add a quote").inView().performClick()
        appears("Save a quote")
        field("Percent of the way through").assertTextContains("41")
        field("Page").assertTextContains("112")
        field("The passage").performTextInput("Onward.")
        button("Save").performClick()
        goes("Save a quote")
        appears("“Onward.”")
        appears("1 saved")
    }

    @Test fun `of a book you finished it starts nowhere`() {
        service.books = listOf(row("Piranesi", "finished", 100.0, id = "c1"))
        opened()
        button("Add a quote").inView().performClick()
        appears("Save a quote")
        assertTrue(there("Percent of the way through"))
        assertFalse(there("100"))
    }

    @Test fun `yours is changed`() {
        have(beware)
        opened()
        pick("Edit")
        appears("Edit quote")
        turns.emulateSavedInstanceStateRestore()
        appears("Edit quote")
        field("The passage").performTextReplacement("Beware the tide.")
        button("Save").performClick()
        appears("“Beware the tide.”")
        assertEquals(1, asked("changeQuote q1").size)
    }

    @Test fun `it's pinned, and taken off again`() {
        have(beware)
        opened()
        pick("Pin to profile")
        appears("Pinned")
        assertTrue("Unpin" in menu())
        button("Unpin").performClick()
        goes("Pinned")
    }

    @Test fun `deleting asks first`() {
        have(beware)
        opened()
        pick("Delete")
        appears("Delete this quote?")
        assertEquals(emptyList<String>(), asked("deleteQuote"))
        button("Delete").performClick()
        goes("“Beware.”")
        assertEquals(1, asked("deleteQuote q1").size)
    }

    @Test fun `what fails is said`() {
        have(beware)
        opened()
        service.before = { if (it.startsWith("deleteQuote")) throw BackendError(500, "", "") }
        pick("Delete")
        appears("Delete this quote?")
        button("Delete").performClick()
        appears("OK")
        assertTrue(there("“Beware.”"))
    }

    @Test fun `it's posted to a club after a yes`() {
        have(beware)
        opened()
        pick("Post to Night Owls")
        appears("Post this quote to Night Owls?")
        page.onNodeWithText("It goes in the club's discussion at Statues · 12%, with your note. Members who haven't read that far won't see it.").assertExists()
        assertEquals(emptyList<String>(), service.posted)
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("postQuote")) hold.await() }
        button("Post").performClick()
        until { notes.now.value?.text == "Posting to Night Owls…" }
        hold.complete(Unit)
        until { notes.now.value?.text == "Posted to Night Owls." }
        assertEquals(1, service.posted.size)
        service.before = { if (it.startsWith("postQuote")) throw BackendError(403, "42501", "") }
        pick("Post to Night Owls")
        appears("Post this quote to Night Owls?")
        button("Post").performClick()
        appears("Couldn't post that.")
        assertNull(notes.now.value)
    }
}
