package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.NoteKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** Recommending a book to friends, or leaving them a note at a spot in it. */
class ShareWithFriendsSheetTest : OnPeople() {
    @Before fun notes() {
        service.withNotes().notesByYou = emptyList()
    }

    private fun open(start: Double? = null, known: Boolean = true) {
        if (known) runBlocking { store.load() }
        shows { ShareWithFriendsSheet(SharedBook("salt", "The Salt Road", start), between, store, { opened += "find" }) { opened += "closed" } }
        appears("Share with friends")
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun way(label: String) = page.onNode(isSelectable() and hasText(label))
    private fun friend(name: String) = page.onNode(isToggleable() and hasText(name))
    /** The button, and not the choice of the same name. */
    private val recommend get() = page.onNode(hasClickAction() and hasText("Recommend") and !isSelectable())
    private val box get() = page.onNode(hasSetTextAction())
    private fun write(words: String) = box.performTextReplacement(words)
    private fun sent() = service.asked.filter { it.startsWith("sendFriendNote") }

    @Test fun `recommends it, with a word or without`() {
        open()
        assertTrue(has(hasText("The Salt Road")))
        way("Recommend").assertIsSelected()
        appears("Your friend gets the book with your note, and can add it to Want to read in one tap.")
        assertTrue(has(says("Why they'd like it (optional)")))
        friend("Ana Reyes").assertIsOff().press()
        friend("Ana Reyes").assertIsOn()
        write("You'll love it.")
        recommend.press()
        until { opened == listOf("closed") }
        assertEquals(listOf("sendFriendNote ana salt Recommend null 'You'll love it.'"), sent())
        assertEquals("Recommended to 1 friend.", notes.now.value?.text)
    }

    @Test fun `leaves a note where you are`() {
        open(41.6)
        way("Note at a spot").press()
        appears("Your friend is told a note is waiting, but can only read it once their own reading gets there. No spoilers.")
        appears("It starts where you are now (41%).")
        page.onNode(hasContentDescription("Where in the book") and hasStateDescription("41%")).performSemanticsAction(SemanticsActions.SetProgress) { it(60f) }
        page.onNode(hasContentDescription("Where in the book") and hasStateDescription("60%")).assertExists()
        friend("Leo Park").press()
        friend("Ana Reyes").press()
        write("  Wow.  ")
        button("Leave the note").press()
        until { opened == listOf("closed") }
        assertEquals(setOf("sendFriendNote leo salt Spot 60 'Wow.'", "sendFriendNote ana salt Spot 60 'Wow.'"), sent().toSet())
        page.everyTargetIsBigEnough()
    }

    @Test fun `a book you don't read starts at its start`() {
        open()
        way("Note at a spot").press()
        appears("Use the percent from your e-reader, or your page divided by the page count.")
        page.onNode(hasContentDescription("Where in the book") and hasStateDescription("Start")).assertExists()
        assertTrue(has(says("Your note")))
    }

    @Test fun `says what's missing until it's there`() {
        open()
        way("Note at a spot").press()
        button("Leave the note").press()
        appears("Pick at least one friend.")
        assertFalse("one thing at a time", has(hasText("Write the note first.")))
        friend("Ana Reyes").press()
        appears("Write the note first.")
        assertFalse(has(hasText("Pick at least one friend.")))
        write("   ")
        button("Leave the note").press()
        assertTrue(has(hasText("Write the note first.")))
        write("Wow.")
        goes("Write the note first.")
        assertEquals(emptyList<String>(), sent())
        way("Recommend").press()
        write("")
        recommend.press()
        until { sent().size == 1 }
    }

    @Test fun `nothing is cut, and a note that's too long stays here`() {
        open()
        friend("Ana Reyes").press()
        // Two of them are one letter with two code points to the database, as the count says.
        write("a".repeat(279) + "👍🏽")
        appears("281/280")
        recommend.press()
        appears("Notes can be 280 characters at most.")
        assertEquals(emptyList<String>(), sent())
        write("a".repeat(280))
        goes("Notes can be 280 characters at most.")
        appears("280/280")
        recommend.press()
        until { sent().size == 1 }
    }

    @Test fun `who got it isn't ticked anymore when somebody didn't`() {
        open()
        runBlocking { service.sendFriendNote("ana", "salt", NoteKind.Recommend, null, null) }
        friend("Ana Reyes").press()
        friend("Leo Park").press()
        recommend.press()
        appears("Recommended to 1 friend. Some didn't go through: You've already recommended this book to them.")
        friend("Leo Park").assertIsOff()
        friend("Ana Reyes").assertIsOn()
        assertEquals(emptyList<String>(), opened)
    }

    @Test fun `who's no longer a friend isn't sent to`() {
        open()
        friend("Ana Reyes").press()
        friend("Leo Park").press()
        page.runOnIdle { runBlocking { service.friendIds = listOf("leo") } }
        runBlocking { store.load(force = true) }
        goes("Ana Reyes")
        recommend.press()
        until { opened == listOf("closed") }
        assertEquals(listOf("sendFriendNote leo salt Recommend null ''"), sent())
    }

    @Test fun `what you picked and wrote stays as the phone turns`() {
        open(41.0)
        way("Note at a spot").press()
        friend("Ana Reyes").press()
        write("Wow.")
        page.onNode(hasContentDescription("Where in the book")).performSemanticsAction(SemanticsActions.SetProgress) { it(70f) }
        turn.emulateSavedInstanceStateRestore()
        friend("Ana Reyes").assertIsOn()
        friend("Leo Park").assertIsOff()
        way("Note at a spot").assertIsSelected()
        way("Recommend").assertIsNotSelected()
        assertTrue(has(hasText("Wow.")))
        page.onNode(hasContentDescription("Where in the book") and hasStateDescription("70%")).assertExists()
    }

    @Test fun `who got it while the phone turned isn't ticked after`() {
        open()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("sendFriendNote leo")) { gate.await(); throw BackendError(500, "XX000", "no") } }
        friend("Ana Reyes").press()
        friend("Leo Park").press()
        recommend.press()
        until { sent().size == 2 }
        turn.emulateSavedInstanceStateRestore()
        gate.complete(Unit)
        appears("Recommended to 1 friend. Some didn't go through: That didn't go through. Try again.")
        friend("Ana Reyes").assertIsOff()
        friend("Leo Park").assertIsOn()
    }

    @Test fun `words aren't lost without a question`() {
        open()
        called("Cancel").press()
        until { opened == listOf("closed") }
    }

    @Test fun `with words it asks first`() {
        open()
        box.performTextInput("Wow.")
        called("Cancel").press()
        appears("Discard what you wrote?")
        dialog("Discard").press()
        until { opened == listOf("closed") }
    }

    @Test fun `without friends it leads to finding some`() {
        service.friendIds = emptyList()
        open()
        appears("Add a friend first, then you can recommend books and leave each other notes.")
        assertFalse(has(hasText("To")))
        button("Find friends").press()
        assertEquals(listOf("find"), opened)
    }

    @Test fun `friends that can't be asked aren't none`() {
        service.before = { if (it == "friendships") throw lost }
        open(known = false)
        appears("You're not connected. Connect to see your friends.")
        service.before = {}
        button("Try again").press()
        appears("Ana Reyes")
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `everything is big enough with large words`() {
        open(41.0)
        way("Note at a spot").press()
        appears("Where in the book")
        page.everyTargetIsBigEnough()
    }

    @Test fun `two of one name can be told apart`() {
        service.people = service.people.map { if (it.person.id == "leo") it.copy(person = it.person.copy(displayName = "Ana Reyes")) else it }
        open()
        friend("Ana Reyes (@leo_reads)").press()
        recommend.press()
        until { sent() == listOf("sendFriendNote leo salt Recommend null ''") }
    }
}
