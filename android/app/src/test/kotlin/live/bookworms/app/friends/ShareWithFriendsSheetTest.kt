package live.bookworms.app.friends

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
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
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Person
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

    private fun open(start: Double? = null, known: Boolean = true, with: List<Person>? = null) {
        if (known) runBlocking { store.load() }
        shows { if (there) ShareWithFriendsSheet(SharedBook("salt", "The Salt Road", start, with), between, buddies, store, { opened += "find" }, { opened += "read $it" }, { "2026-12-31" }) { opened += "closed" } }
        appears(if (with == null) "Share with friends" else "Leave a note")
    }

    /** The sheet is on the screen. */
    private var there by mutableStateOf(true)

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun way(label: String) = page.onNode(isSelectable() and hasText(label))
    private fun friend(name: String) = page.onNode(isToggleable() and hasText(name))
    /** The button, and not the choice of the same name. */
    private val recommend get() = page.onNode(hasClickAction() and hasText("Recommend") and !isSelectable())
    private val box get() = page.onNode(hasSetTextAction())
    private fun write(words: String) = box.performTextReplacement(words)
    private fun started() = service.asked.filter { it.startsWith("startBuddyRead") }
    /** Friends by these names. */
    private fun befriend(names: List<String>) {
        service.people += names.map { reader(it.lowercase(), it) }
        service.friendIds = names.map { it.lowercase() }
    }
    private fun day(name: String) = page.onNode(hasClickAction() and hasContentDescription(name, substring = true))
    private fun pickDay(says: String) {
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText(says, substring = true)).performClick()
        button("Set").performClick()
        page.waitForIdle()
    }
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
        appears("Add a friend first, then you can recommend books, leave each other notes and read together.")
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
        way("Buddy read").press()
        page.onNode(isToggleable() and hasText("Add dates")).press()
        appears("Finish by: Jan 27, 2027")
        page.everyTargetIsBigEnough()
    }

    // Reading it together

    @Test fun `starts reading it together, and leads there`() {
        open(41.0)
        way("Buddy read").press()
        appears("Read it together, up to 20 of you. Everyone who joins sees each other's progress in this book and can leave notes along the way. Add dates now or later, and split it into weeks on the buddy read.")
        assertFalse("no note goes with it", has(hasSetTextAction()))
        assertFalse(has(says("Where in the book")))
        button("Start the buddy read").press()
        appears("Pick at least one friend.")
        friend("Leo Park").press()
        friend("Ana Reyes").press()
        button("Start the buddy read").press()
        until { opened == listOf("closed", "read buddy-1") }
        assertEquals(listOf("startBuddyRead salt [ana, leo] null null"), started())
        assertEquals(emptyList<String>(), sent())
    }

    @Test fun `its days start today and end four weeks on`() {
        open()
        way("Buddy read").press()
        friend("Ana Reyes").press()
        assertFalse(has(says("Finish by")))
        page.onNode(isToggleable() and hasText("Add dates")).assertIsOff().press()
        appears("Start: Dec 31, 2026")
        appears("Finish by: Jan 27, 2027")
        day("Finish by").press()
        pickDay("January 30, 2027")
        turn.emulateSavedInstanceStateRestore()
        appears("Finish by: Jan 30, 2027")
        way("Buddy read").assertIsSelected()
        button("Start the buddy read").press()
        until { started() == listOf("startBuddyRead salt [ana] 2026-12-31 2027-01-30") }
    }

    @Test fun `days that were taken away again don't go with it`() {
        open()
        way("Buddy read").press()
        friend("Ana Reyes").press()
        repeat(2) { page.onNode(isToggleable() and hasText("Add dates")).press() }
        button("Start the buddy read").press()
        until { started() == listOf("startBuddyRead salt [ana] null null") }
    }

    @Test fun `nineteen friends are a full one`() {
        befriend(List(21) { "Friend${'a' + it}" })
        open()
        way("Buddy read").press()
        for (i in 0 until 18) friend("Friend${'a' + i}").press()
        assertFalse(has(says("That's a full buddy read.")))
        friend("Friends").press()
        appears("That's a full buddy read. For a bigger group, start a club in Social.")
        friend("Friendt").assertIsNotEnabled()
        friend("Frienda").assertIsEnabled().press()
        friend("Friendt").assertIsEnabled()
        goes("That's a full buddy read.")
        // A recommendation goes to as many as you like.
        way("Recommend").press()
        for (name in listOf("Frienda", "Friendt", "Friendu")) friend(name).press()
        way("Buddy read").press()
        appears("A buddy read is up to 20 readers, you among them. For a bigger group, start a club in Social.")
        button("Start the buddy read").press()
        page.waitForIdle()
        assertEquals(emptyList<String>(), started())
        friend("Friendu").press()
        friend("Friendt").press()
        button("Start the buddy read").press()
        until { started().size == 1 }
    }

    @Test fun `what stops it is said, and the sheet stays`() {
        service.before = { if (it.startsWith("startBuddyRead")) throw BackendError(400, "P0001", "buddy_read_limit", "You're in 10 buddy reads already. Leave one first.") }
        open()
        way("Buddy read").press()
        friend("Ana Reyes").press()
        button("Start the buddy read").press()
        appears("You're in 10 buddy reads already. Leave one first.")
        assertEquals(emptyList<String>(), opened)
    }

    @Test fun `when you left meanwhile it opens nothing`() {
        open()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("startBuddyRead")) gate.await() }
        way("Buddy read").press()
        friend("Ana Reyes").press()
        button("Start the buddy read").press()
        until { started().size == 1 }
        called("Cancel").press()
        until { opened == listOf("closed") }
        page.runOnIdle { there = false }
        gate.complete(Unit)
        until { runCatching { buddies.mine.value.reads!!.size == 1 }.getOrDefault(false) || service.buddyReads.size == 1 }
        page.waitForIdle()
        assertEquals(listOf("closed"), opened)
        // Nor the next time the sheet is open.
        page.runOnIdle { there = true }
        appears("Share with friends")
        called("Cancel").press()
        until { opened.size == 2 }
        assertEquals(listOf("closed", "closed"), opened)
    }

    @Test fun `in one, a note goes to those who read it with you`() {
        open(41.0, with = listOf(service.somebody("ana"), service.somebody("priya")))
        assertFalse("nothing else to do", has(isSelectable()))
        friend("Priya Nair").press()
        assertFalse("your other friends aren't in it", has(hasText("Leo Park")))
        appears("It starts where you are now (41%).")
        write("Wow.")
        button("Leave the note").press()
        until { sent().size == 1 }
        assertTrue(sent().single().startsWith("sendFriendNote priya salt Spot 41"))
    }

    @Test fun `two of one name can be told apart`() {
        service.people = service.people.map { if (it.person.id == "leo") it.copy(person = it.person.copy(displayName = "Ana Reyes")) else it }
        open()
        friend("Ana Reyes (@leo_reads)").press()
        recommend.press()
        until { sent() == listOf("sendFriendNote leo salt Recommend null ''") }
    }
}
