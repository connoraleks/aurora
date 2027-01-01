package live.bookworms.app.friends

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import androidx.lifecycle.lifecycleScope
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.Lending
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** "Lend this copy": in a book's More, and as a sheet from its menu. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class LendTest : OnPeople() {
    private var private by mutableStateOf(false)
    private var hidden by mutableStateOf(false)
    private var there by mutableStateOf(true)
    private val here get() = LendingHere(loans, hidden) { "2026-12-31" }
    private val broken = BackendError(500, "XX000", "no")

    @Before fun lends() { service.withLending() }

    private fun book(id: String): ShelfRow = service.books.first { it.id == id }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun switch() = page.onNode(isToggleable() and hasText("Friends can borrow it"))
    private fun yours(id: String) = service.lending.find { it.copyId == id }
    private fun refuses(part: String, error: BackendError = broken) { service.before = { if (it.startsWith(part)) throw error } }
    private fun later(work: suspend () -> Unit) { page.runOnIdle { page.activity.lifecycleScope.launch { work() } } }

    private fun inPage(content: @Composable () -> Unit) = shows { Column(Modifier.verticalScroll(rememberScrollState())) { if (there) content() } }

    /** In More, opened. */
    private fun row(id: String, value: String) {
        inPage { LendRow(book(id), here, private) }
        appears(value)
        button("Lend this copy").press()
    }

    private fun sheet(id: String) {
        shows { if (there) LendSheet(book(id), here, private) { there = false } }
        appears("Lend this copy")
    }

    // The row in More

    @Test fun `a row tells how it stands`() {
        inPage { for (id in listOf("lantern", "comet", "tide")) LendRow(book(id), here, private) }
        for (words in listOf("With Leo", "Ana asked", "Off")) appears(words)
    }

    @Test fun `a book you borrowed has none`() {
        inPage { LendRow(book("pear"), here, private); LendRow(book("tide"), here, private) }
        appears("Off")
        assertEquals(1, page.onAllNodes(hasText("Lend this copy")).fetchSemanticsNodes().size)
    }

    @Test fun `what couldn't be asked isn't Off`() {
        refuses("my")
        inPage { LendRow(book("tide"), here, private) }
        appears("Lend this copy")
        assertFalse(has(says("Off")))
        button("Lend this copy").press()
        appears("Couldn't load how you lend it.")
        assertFalse(has(isToggleable()))
        service.before = {}
        button("Try again").press()
        appears("Friends can borrow it")
        appears("Off")
    }

    @Test fun `while only what you borrow is unknown a book that may be a friend's can't be lent`() {
        refuses("myBorrowing")
        inPage { LendRow(book("pear"), here, private); LendRow(book("comet"), here, private) }
        appears("Ana asked")
        assertFalse(has(says("Off")))
    }

    // How it's lent

    @Test fun `it goes on the shelf, and nothing looks done before it is`() {
        row("tide", "Off")
        switch().assertIsOff()
        assertTrue(has(says(Lending.PROMISE)) && has(says(Lending.PAPER_ONLY)))
        assertFalse(has(says("Remind them after")))
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setLending")) gate.await() }
        switch().press()
        until { service.asked.any { it == "setLending tide true 28 ''" } }
        assertFalse("something turns where the switch was", has(isToggleable()))
        assertFalse(has(says("Remind them after")))
        gate.complete(Unit)
        appears("Remind them after")
        switch().assertIsOn()
        assertTrue(has(isSelected() and hasText("4 weeks")))
        assertFalse(has(hasText("Off")))
    }

    @Test fun `when to remind them, and the note`() {
        row("comet", "Ana asked")
        button("2 weeks").press()
        until { has(isSelected() and hasText("2 weeks")) }
        assertEquals("setLending comet true 14 'Signed, please keep the jacket on'", service.asked.last { it.startsWith("set") })
        button("4 weeks").assertExists()
        button("No date").press()
        until { yours("comet")?.let { it.remindDays == null } == true }
        assertFalse("nothing to save yet", has(hasText("Save note")))
        field("Note for whoever has it").performTextReplacement("  Mind the spine ")
        // The days are saved without the half-written note.
        button("2 weeks").press()
        until { yours("comet")?.remindDays == 14 }
        assertEquals("Signed, please keep the jacket on", yours("comet")?.note)
        button("Save note").press()
        until { yours("comet")?.note == "Mind the spine" }
        goes("Save note")
        assertEquals("setLending comet true 14 'Mind the spine'", service.asked.last { it.startsWith("set") })
    }

    @Test fun `a note that's too long is pointed out and kept`() {
        row("comet", "Ana asked")
        field("Note for whoever has it").performTextReplacement("a".repeat(141))
        appears("That's 141 characters. This can have 140.")
        button("Save note").assertIsNotEnabled()
        field("Note for whoever has it").performTextReplacement("a".repeat(140))
        goes("That's 141")
        button("Save note").press()
        until { yours("comet")?.note?.length == 140 }
    }

    @Test fun `what you typed outlives an answer that comes meanwhile, and a phone that's turned`() {
        row("comet", "Ana asked")
        field("Note for whoever has it").performTextReplacement("Mine")
        service.lending = service.lending.map { it.copy(note = "From the website") }
        later { loans.load(force = true) }
        page.waitForIdle()
        turn.emulateSavedInstanceStateRestore()
        appears("Mine")
        assertFalse(has(says("From the website")))
        field("Note for whoever has it").performTextReplacement("From the website")
        goes("Save note")
        service.lending = service.lending.map { it.copy(note = "And again") }
        later { loans.load(force = true) }
        appears("And again")
    }

    @Test fun `what didn't go through says so, and is as it was`() {
        refuses("setLending")
        row("tide", "Off")
        switch().press()
        appears("That didn't go through")
        dialog("OK").press()
        switch().assertIsOff()
    }

    @Test fun `off the shelf while somebody waits is asked first`() {
        row("comet", "Ana asked")
        switch().press()
        appears("Take it off the lending shelf?")
        appears("One friend is waiting for it, and their request goes away.")
        dialog("Cancel").press()
        goes("Take it off the lending shelf?")
        switch().assertIsOn()
        service.lending = service.lending.map { if (it.copyId == "comet") it.copy(waiting = it.waiting + service.request("r-priya", "priya")) else it }
        later { loans.load(force = true) }
        appears("Priya Nair")
        switch().press()
        appears("2 friends are waiting for it, and their requests go away.")
        dialog("Take it off").press()
        until { yours("comet") == null }
        appears("Off")
    }

    @Test fun `a private book says why it can't be lent, and a hidden library that nobody sees it`() {
        row("comet", "Ana asked")
        hidden = true
        appears(Lending.HIDDEN_LIBRARY)
        private = true
        appears(Lending.PRIVATE_BOOK)
        assertFalse(has(isToggleable()) || has(says(Lending.HIDDEN_LIBRARY)))
    }

    // While it's out

    @Test fun `who has it, and asking for it back`() {
        row("lantern", "With Leo")
        for (words in listOf("Leo is 34% in", "Due back Jan 9.")) assertTrue(words, has(says(words)))
        button("Ask for it back").press()
        appears("Optional. Leo gets one friendly message, and the book is yours until you lend it again.")
        field("A word for Leo").performTextReplacement("a".repeat(201))
        appears("That's 201 characters. This can have 200.")
        button("Send").assertIsNotEnabled()
        field("A word for Leo").performTextReplacement("No rush")
        button("Cancel").press()
        goes("A word for Leo")
        button("Ask for it back").press()
        appears("No rush")
        button("Send").press()
        appears("You asked for it back.")
        assertTrue(service.asked.contains("askForBack l-lantern 'No rush'"))
        assertFalse(has(hasText("Ask for it back")) || has(says("A word for Leo")))
        button("I have it back").press()
        appears("It's home, and yours for now. Friends can't ask for it until you're done with it.")
        appears("Yours for now")
        button("Ready to lend again").press()
        goes("It's home")
        appears("Friends can borrow it")
    }

    @Test fun `a question that doesn't go through keeps your words`() {
        refuses("askForBack")
        row("lantern", "With Leo")
        button("Ask for it back").press()
        field("A word for Leo").performTextReplacement("No rush")
        button("Send").press()
        appears("That didn't go through")
        dialog("OK").press()
        appears("No rush")
    }

    @Test fun `somebody you can't see has it`() {
        service.lending = service.lending.map { if (it.copyId == "lantern") it.copy(loan = it.loan!!.copy(person = null, percent = null, dueOn = "2026-12-20"), waiting = listOf(service.request("r-ana", "ana"))) else it }
        row("lantern", "With A friend")
        for (words in listOf("A friend has it", "Was due Dec 20.", "Ana Reyes", "Asked Dec 29")) assertTrue(words, has(says(words)))
        assertFalse("nobody gets it while it's out", has(says("Lend it")))
        button("Ask for it back").press()
        appears("A word for your friend")
        appears("Your friend gets one friendly message")
    }

    // Who waits

    @Test fun `who asked is lent it, or told not now`() {
        service.lending = service.lending.map { if (it.copyId == "comet") it.copy(waiting = it.waiting + service.request("r-priya", "priya")) else it }
        row("comet", "2 waiting")
        assertTrue(has(isHeading() and hasText("WAITING")))
        for (words in listOf("“No rush, any time after the holidays”", "Asked Dec 29")) assertTrue(words, has(says(words)))
        called("Not now: Ana Reyes").press()
        goes("Ana Reyes")
        assertEquals(Lending.SAID_NOT_NOW, notes.now.value?.text)
        called("Lend it: Priya Nair").press()
        appears("With Priya")
        appears("Priya has it")
        assertEquals("r-priya", yours("comet")?.loan?.id)
    }

    @Test fun `kept for yourself, who waits stays in line`() {
        service.lending = service.lending.map { if (it.copyId == "comet") it.copy(kept = true) else it }
        row("comet", "Yours for now")
        appears("It's home, and yours for now. Friends stay on the waitlist until you're done with it.")
        called("Lend it: Ana Reyes").assertExists()
    }

    @Test fun `whoever you block is out of it at once`() {
        row("lantern", "With Leo")
        later { store.block(service.somebody("leo")) }
        appears("A friend has it")
        assertFalse(has(says("Leo")))
    }

    // The sheet

    @Test fun `as a sheet it has the book on top, and asks before words are lost`() {
        sheet("comet")
        for (words in listOf("The Paper Comet", "Bea Strand", "Friends can borrow it")) appears(words)
        field("Note for whoever has it").performTextReplacement("Mine")
        called("Cancel").press()
        appears("Discard what you wrote?")
        dialog("Keep writing").press()
        goes("Discard what you wrote?")
        button("Save note").press()
        goes("Save note")
        called("Cancel").press()
        until { !there }
    }

    @Test fun `what fails once the sheet is gone is told`() {
        sheet("comet")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setLending")) { gate.await(); throw broken } }
        button("2 weeks").press()
        until { service.asked.any { it.startsWith("setLending") } }
        called("Cancel").press()
        until { !there }
        gate.complete(Unit)
        until { notes.now.value?.text == "That didn't go through. Try again." }
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    fun `everything can be reached with large text on a small phone`() {
        service.lending = service.lending.map { it.copy(waiting = listOf(service.request("r-ana", "ana", "No rush, any time after the holidays"))) }
        inPage {
            LendContent("lantern", here, false, rememberSaving("one"))
            LendContent("comet", here, false, rememberSaving("two"))
        }
        later { loans.load() }
        appears("Ask for it back")
        page.everyTargetIsBigEnough()
    }
}
