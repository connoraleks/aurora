package live.bookworms.app.shelves

import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.rules.FoundBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A book for a friend's shelf, which they say yes or no to. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SuggestBookSheetTest : OnShelf() {
    private val kindred = FoundBook("Kindred", authors = listOf("Octavia E. Butler"), openLibraryId = "OL9W")
    private val why = "Why it belongs (optional)"

    private fun finding() {
        open()
        appears("Suggest a book")
        until { yourBooks.books.value != null }
        button("Suggest a book").press()
        appears("Search for a book to suggest")
    }

    /** With one of yours picked. */
    private fun picking(title: String = "Tide Charts") {
        finding()
        appears(title)
        page.onNode(hasText(title) and hasClickAction()).press()
        appears(why)
    }

    private fun send() = dialog("Send to Ana").press()

    @Test fun `it says whose shelf it is for and who decides`() {
        finding()
        appears("For Ana's shelf, Cozy for beginners. Ana decides whether it goes on.")
        picking2()
        assertTrue("with the book picked too", has(says("Ana decides whether it goes on.")))
    }

    private fun picking2() {
        page.onNode(hasText("Tide Charts") and hasClickAction()).press()
        appears(why)
    }

    @Test fun `any book is found, sent with why, and waits on the page`() {
        service.found = { if (it == "kindred") listOf(kindred) else emptyList() }
        finding()
        write("Search for a book to suggest", "kindred")
        appears("Kindred")
        page.onNode(hasText("Kindred") and hasClickAction()).press()
        appears(why)
        write(why, "  It's short.  ")
        send()
        appears("Sent. Ana decides whether it goes on.")
        appears("You suggested Kindred. Ana hasn't answered yet.")
        assertEquals("It's short.", there().suggestions.single().note)
        assertEquals(1, asked("suggestForShelf").size)
    }

    @Test fun `why can be left out`() {
        picking()
        send()
        appears("You suggested Tide Charts.")
        assertEquals(null, there().suggestions.single().note)
    }

    @Test fun `another can be picked instead`() {
        picking()
        write(why, "For the sea.")
        page.onNode(androidx.compose.ui.test.hasContentDescription("Back") and hasClickAction() and androidx.compose.ui.test.hasAnyAncestor(androidx.compose.ui.test.isDialog())).press()
        appears("Kettle and Crow")
        page.onNode(hasText("Kettle and Crow") and hasClickAction() and androidx.compose.ui.test.hasAnyAncestor(androidx.compose.ui.test.isDialog())).press()
        appears("For the sea.")
        send()
        appears("That book is on the shelf already.")
        assertTrue("what you wrote stays", has(hasText("For the sea.")))
    }

    @Test fun `too long is pointed out, whole`() {
        picking()
        write(why, "x".repeat(281))
        appears("That's 281 characters. This can have 280.")
        dialog("Send to Ana").assertIsNotEnabled()
        assertTrue(has(hasText("x".repeat(281))))
    }

    @Test fun `what the database refuses is said in words`() {
        service.refusesShelves = "shelf_suggestion_rate_limit"
        picking()
        send()
        appears("You've made a lot of suggestions today. Try again tomorrow.")
        assertFalse(has(says("Sent.")))
    }

    @Test fun `without a connection it stays as it was`() {
        picking()
        write(why, "For the sea.")
        refuses("suggestForShelf", lost)
        send()
        appears("You're offline. Check your connection and try again.")
        assertTrue(has(hasText("For the sea.")))
    }

    @Test fun `one whose answer got lost went once`() {
        picking()
        loses("suggestForShelf")
        send()
        appears("You suggested Tide Charts.")
        assertEquals(1, there().suggestions.size)
        assertEquals(1, asked("suggestForShelf").size)
    }

    @Test fun `a second tap sends nothing more`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("suggestForShelf")) answer.await() }
        picking()
        send()
        until { asked("suggestForShelf").size == 1 }
        assertFalse("the button is at work", has(hasText("Send to Ana")))
        answer.complete(Unit)
        appears("You suggested Tide Charts.")
        assertEquals(1, asked("suggestForShelf").size)
    }

    @Test fun `what you wrote survives a turned phone and a slip`() {
        picking()
        write(why, "For the sea.")
        turn.emulateSavedInstanceStateRestore()
        appears("For the sea.")
        called("Cancel").press()
        appears("Discard what you wrote?")
        dialog("Keep writing").press()
        goes("Discard what you wrote?")
        assertTrue(has(hasText("For the sea.")))
        assertTrue(asked("suggestForShelf").isEmpty())
    }
}
