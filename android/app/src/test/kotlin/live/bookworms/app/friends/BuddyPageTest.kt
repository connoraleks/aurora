package live.bookworms.app.friends

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.pretendMenu
import live.bookworms.app.library.row
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.NoteKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** The page of a book you read together. */
class BuddyPageTest : OnPeople() {
    @Before fun reads() {
        service.withNotes().withBuddies()
        service.books = listOf(road("reading", 41.0))
    }

    private fun road(status: String, percent: Double) = row("The Salt Road", status, percent, "Ines Duarte", id = "copy").let { it.copy(book = it.book.copy(id = "salt")) }

    private val menu = pretendMenu { opened += it }
    private fun show(id: String = "b-salt") {
        runBlocking { yourBooks.load() }
        shows {
            CompositionLocalProvider(LocalBookMenu provides menu) {
                BuddyPage(id, buddies, between, store, yourBooks, adding, ME, true, doors, { opened += "share ${it.title} at ${it.start} with ${it.with?.map { one -> one.id }}" }, service::scheduleSource, { time }) { opened += "back" }
            }
        }
    }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun changed(id: String = "b-salt", change: (BuddyRead) -> BuddyRead) { service.buddyReads = service.buddyReads.map { if (it.id == id) change(it) else it } }
    private fun asked(start: String) = service.asked.filter { it.startsWith(start) }
    private fun refuses(vararg parts: String, error: BackendError = BackendError(500, "XX000", "no")) { service.before = { asked -> if (parts.any(asked::startsWith)) throw error } }
    /** Somebody's line, which leads to their page. */
    private fun line(name: String) = page.onNode(hasClickAction() and hasText(name) and !hasText("Buddy read", substring = true))
    private fun more(name: String) = page.onNode(hasClickAction() and hasContentDescription("More for $name"))

    // What it says

    @Test fun `says which book, who with and when`() {
        show()
        appears("BUDDY READ")
        listOf("The Salt Road", "With Ana and Leo", "Dec 21 – Jan 17").forEach { assertTrue(it, has(says(it))) }
        page.onNode(hasClickAction() and hasText("The Salt Road")).press()
        assertEquals(listOf("book salt"), opened)
    }

    @Test fun `says where everyone is, furthest first, and who leads where`() {
        show()
        appears("Where everyone is")
        line("Ana Reyes").assertExists()
        assertTrue(has(hasText("Ana Reyes") and hasText("62%")))
        assertTrue(has(hasText("You") and hasText("Host") and hasText("41%")))
        assertTrue(has(hasText("Leo Park") and hasText("Invited")))
        val tops = listOf("Ana Reyes", "You", "Leo Park").map { line(it).getUnclippedBoundsInRoot().top }
        assertEquals(tops.sorted(), tops)
        line("Ana Reyes").press()
        line("You").press()
        assertEquals(listOf("person ana_reads", "person sam"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a rating waits until you finish too`() {
        changed { it.copy(members = listOf(service.buddy(ME, 41.0, BuddyRole.Host), service.buddy("ana", 100.0, rating = 9))) }
        show()
        appears("Their rating shows when you finish.")
        assertTrue(has(hasText("Ana Reyes") and hasText("Finished")))
        changed { it.copy(members = listOf(service.buddy(ME, 100.0, BuddyRole.Host), service.buddy("ana", 100.0, rating = 9))) }
        later { buddies.open("b-salt") }
        appears("Finished · 4.5★")
        assertFalse(has(says("Their rating shows")))
    }

    // Asked into it

    @Test fun `invited, it says what joining means, and joining opens the rest`() {
        show("b-emma")
        appears("You're invited")
        appears("Join to read Emma together. Everyone who joins sees each other's progress in this one book, whatever their privacy setting, and once you both finish, each other's rating. You can leave each other notes that open when you get there.")
        // How far they are is for who joined.
        assertTrue(has(hasText("Priya Nair") and hasText("Joined")))
        assertFalse(has(says("Not started")) || has(says("Notes along the way")) || has(says("Invite friends")) || has(says("Leave this buddy read")) || has(says("Start reading")))
        button("Join").press()
        goes("You're invited")
        appears("Notes along the way")
        assertTrue(has(hasText("Priya Nair") and hasText("35%")))
        assertEquals(listOf("answerBuddyRead b-emma true"), asked("answer"))
    }

    @Test fun `declining closes it`() {
        show("b-emma")
        appears("You're invited")
        button("Decline").press()
        until { opened == listOf("back") }
        // It isn't "not open to you" in the moment before it closes.
        assertFalse(has(says("isn't open to you")))
        assertEquals(listOf("answerBuddyRead b-emma false"), asked("answer"))
    }

    @Test fun `an answer that didn't go through says so, and asks once`() {
        show("b-emma")
        appears("You're invited")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answer")) { gate.await(); throw BackendError(500, "XX000", "no") } }
        repeat(2) { button("Join").press() }
        page.waitForIdle()
        gate.complete(Unit)
        appears("That didn't go through.")
        dialog("OK").press()
        assertEquals(1, asked("answer").size)
        assertTrue(has(says("You're invited")))
        assertTrue(opened.isEmpty())
    }

    // Your own place

    @Test fun `logs in your copy, in whichever edition it is`() {
        service.books = listOf(row("The Salt Road", "reading", 41.0, "Ines Duarte", id = "other"))
        show()
        appears("Log progress")
        button("Log progress").press()
        assertEquals(listOf("log other"), opened)
        assertFalse(has(says("Start reading")))
    }

    @Test fun `a finished one has nothing to log`() {
        service.books = listOf(road("finished", 100.0))
        show()
        appears("Where everyone is")
        assertFalse(has(says("Log progress")) || has(says("Start reading")))
    }

    @Test fun `nothing is offered until your library is known`() {
        service.before = { if (it == "library") throw lost }
        show()
        appears("Where everyone is")
        assertFalse(has(says("Log progress")) || has(says("Start reading")) || has(says("Add the book to your library")))
    }

    @Test fun `one you don't have is started from here, once`() {
        service.books = emptyList()
        show()
        appears("Add the book to your library and log your reading to show up here.")
        val start = button("Start reading").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { repeat(2) { start() } }
        appears("Log progress")
        assertEquals(1, asked("shelve").size)
        assertFalse(has(says("Add the book to your library")))
    }

    // Hosts

    @Test fun `a host makes co-hosts and takes that back`() {
        show()
        appears("Where everyone is")
        assertFalse(has(hasContentDescription("More for Sam Rivers")) || has(hasContentDescription("More for You")))
        more("Ana Reyes").press()
        pick("Make co-host")
        until { has(hasText("Ana Reyes") and hasText("Co-host")) }
        more("Ana Reyes").press()
        pick("Remove as co-host")
        until { !has(hasText("Ana Reyes") and hasText("Co-host")) }
        assertEquals(listOf("setBuddyCohost b-salt ana true", "setBuddyCohost b-salt ana false"), asked("setBuddyCohost"))
    }

    @Test fun `who hasn't joined can only be uninvited, and that's asked first`() {
        show()
        appears("Where everyone is")
        more("Leo Park").press()
        assertFalse(has(hasText("Make co-host")))
        pick("Cancel invitation")
        appears("Cancel Leo Park's invitation?")
        appears("They can't be invited back to this one.")
        assertTrue(asked("remove").isEmpty())
        dialog("Cancel invitation").press()
        until { !has(hasText("Leo Park") and hasText("Invited")) }
        assertEquals(listOf("removeFromBuddyRead b-salt leo"), asked("remove"))
    }

    @Test fun `taking somebody out is asked first, and goes away when they left meanwhile`() {
        show()
        appears("Where everyone is")
        more("Ana Reyes").press()
        pick("Take out of this buddy read")
        appears("Take Ana Reyes out of this buddy read?")
        changed { read -> read.copy(members = read.members.filter { it.person.id != "ana" }) }
        later { buddies.open("b-salt") }
        goes("Take Ana Reyes out")
        assertTrue(asked("remove").isEmpty())
    }

    @Test fun `a co-host has no menu for the host, and who loses it has none at all`() {
        changed { it.copy(role = BuddyRole.CoHost, members = listOf(service.buddy(ME, 41.0, BuddyRole.CoHost), service.buddy("ana", 62.5, BuddyRole.Host), service.buddy("leo", 5.0))) }
        show()
        appears("Where everyone is")
        more("Ana Reyes").assertDoesNotExist()
        more("Leo Park").press()
        pick("Take out of this buddy read")
        appears("Take Leo Park out")
        changed { it.copy(role = BuddyRole.Reader, members = listOf(service.buddy(ME, 41.0), service.buddy("ana", 62.5, BuddyRole.Host), service.buddy("leo", 5.0))) }
        later { buddies.open("b-salt") }
        goes("Take Leo Park out")
        more("Leo Park").assertDoesNotExist()
    }

    // Notes

    @Test fun `has the notes of its own people about this book`() {
        service.notesToYou += service.noteOf("n-priya", "priya", NoteKind.Spot, "Not in it", 10.0, reached = true)
        show()
        appears("Notes along the way")
        listOf("Ana Reyes left you a note", "That storm!", "Wait for the letter.").forEach { appears(it) }
        // A recommendation isn't one, and neither is what somebody else left you.
        assertFalse(has(says("You recommended")) || has(says("Not in it")) || has(says("Leave your buddies a note")))
        button("Leave a note").press()
        assertEquals(listOf("share The Salt Road at 41.0 with [ana]"), opened)
    }

    @Test fun `without any it says what they're for, and alone there's nobody to leave one`() {
        service.notesToYou = emptyList(); service.notesAhead = emptyList(); service.notesByYou = emptyList()
        changed { it.copy(members = listOf(service.buddy(ME, 41.0, BuddyRole.Host), service.buddy("leo", joined = false))) }
        show()
        appears("Leave your buddies a note at the spot you're at. Each of them sees it when their own reading gets there.")
        assertFalse(has(hasText("Leave a note")))
    }

    @Test fun `notes that couldn't be asked aren't none`() {
        refuses("bookNotes")
        show()
        appears("Couldn't load your notes here.")
        assertFalse(has(says("Leave your buddies a note")))
        service.before = {}
        button("Try again").press()
        appears("That storm!")
    }

    // More friends

    @Test fun `asks more friends in, as many as there's room for`() {
        service.people += listOf("bo", "cy").map { reader(it, it.uppercase()) }
        service.friendIds += listOf("bo", "cy")
        // Nineteen with you, so one more.
        service.people += (1..16).map { reader("r$it", "Reader $it") }
        changed { read -> read.copy(members = read.members + (1..16).map { service.buddy("r$it", 1.0) }) }
        show()
        appears("Invite more friends")
        button("Invite friends").press()
        appears("Send invitations")
        button("Send invitations").assertIsNotEnabled()
        // Who's in it already isn't there.
        assertFalse(has(isToggleable() and hasText("Ana Reyes")))
        page.onNode(isToggleable() and hasText("BO")).press()
        page.onNode(isToggleable() and hasText("CY")).assertIsNotEnabled()
        button("Send invitations").assertIsEnabled().press()
        goes("Send invitations")
        assertEquals(listOf("inviteToBuddyRead b-salt [bo]"), asked("invite"))
        assertEquals("Invited 1 friend.", notes.now.value?.text)
        appears("This buddy read is full (20 readers). For a bigger group, start a club in Social.")
    }

    @Test fun `who can't be asked again is named, and the sheet stays`() {
        service.people += reader("bo", "Bo Lind")
        service.friendIds += "bo"
        service.takenOut = mapOf("b-salt" to setOf("bo"))
        show()
        appears("Invite more friends")
        button("Invite friends").press()
        appears("Send invitations")
        page.onNode(isToggleable() and hasText("Bo Lind")).press()
        button("Send invitations").press()
        appears("Bo Lind can't be invited to this one.")
        assertTrue(has(isToggleable() and hasText("Bo Lind")))
    }

    @Test fun `with every friend in it there's nobody to ask`() {
        show()
        appears("All your friends are already here.")
        assertFalse(has(hasText("Invite friends")))
    }

    @Test fun `friends that couldn't be asked aren't all here`() {
        refuses("friendships")
        show()
        appears("Couldn't load your friends.")
        assertFalse(has(says("All your friends are already here.")))
    }

    // Leaving

    @Test fun `leaving is asked first and closes it`() {
        show()
        appears("Leave this buddy read")
        button("Leave this buddy read").press()
        appears("Your buddies stop seeing your progress in this book here.")
        assertTrue(asked("leave").isEmpty())
        dialog("Leave").press()
        until { opened == listOf("back") }
        assertFalse(has(says("isn't open to you")))
        assertEquals(listOf("leaveBuddyRead b-salt"), asked("leave"))
    }

    @Test fun `when leaving didn't go through you're still in it`() {
        show()
        appears("Leave this buddy read")
        refuses("leaveBuddyRead")
        button("Leave this buddy read").press()
        dialog("Leave").press()
        appears("That didn't go through.")
        dialog("OK").press()
        assertTrue(opened.isEmpty())
        appears("Where everyone is")
    }

    // When it can't be seen

    @Test fun `one that isn't open to you says so`() {
        show("b-none")
        appears("This buddy read isn't open to you")
    }

    @Test fun `one that couldn't be asked isn't closed to you`() {
        refuses("buddyRead b-salt")
        show()
        appears("Couldn't load this buddy read.")
        assertFalse(has(says("isn't open to you")))
        service.before = {}
        button("Try again").press()
        appears("Where everyone is")
    }

    @Test fun `what's from before says so`() {
        show()
        appears("Where everyone is")
        refuses("buddyRead b-salt", error = lost)
        later { buddies.open("b-salt") }
        appears("These may be out of date. You're not connected.")
        assertTrue(has(hasText("Ana Reyes") and hasText("62%")))
    }

    @Test fun `taken out while you look, it closes what lies over it and says so`() {
        show()
        appears("Invite more friends")
        button("Leave this buddy read").press()
        appears("Your buddies stop seeing")
        service.buddyReads = service.buddyReads.filter { it.id != "b-salt" }
        later { buddies.open("b-salt") }
        appears("This buddy read isn't open to you")
        goes("Your buddies stop seeing")
        assertTrue(opened.isEmpty())
    }

    @Test fun `coming back asks again`() {
        show()
        appears("Where everyone is")
        changed { read -> read.copy(members = read.members.map { if (it.person.id == "ana") it.copy(percent = 80.0) else it }) }
        page.activityRule.scenario.moveToState(Lifecycle.State.STARTED)
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        until { has(hasText("Ana Reyes") and hasText("80%")) }
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `everything is big enough with large words and twenty readers`() {
        service.people += (1..17).map { reader("r$it", "Reader Number $it With a Long Name") }
        changed { read -> read.copy(members = read.members + (1..17).map { service.buddy("r$it", 1.0) }) }
        show()
        appears("This buddy read is full")
        page.everyTargetIsBigEnough()
    }
}
