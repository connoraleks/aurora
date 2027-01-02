package live.bookworms.app.friends

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.push.AlertState
import live.bookworms.app.push.pretendAlerts
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** The days and weeks of a book you read together: on its page, and as a host changes them. */
class ScheduleTest : OnPeople() {
    @Before fun reads() {
        service.withNotes().withBuddies()
        service.chapters = ChapterLists(text = List(20) { TextChapter("Chapter ${it + 1}", it * 5.0) })
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun changed(change: (BuddyRead) -> BuddyRead) { service.buddyReads = service.buddyReads.map { if (it.id == "b-salt") change(it) else it } }
    private fun saved() = service.asked.filter { it.startsWith("setBuddySchedule") }
    private fun week(number: Int) = page.onNode(hasSetTextAction() and hasText("What week $number covers"))
    private fun pickDay(field: String, says: String) {
        page.onNode(hasClickAction() and hasContentDescription(field, substring = true)).performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText(says, substring = true)).performClick()
        button("Set").performClick()
        page.waitForIdle()
    }

    // On the page

    private fun show() = shows { BuddyPage("b-salt", buddies, between, store, yourBooks, adding, ME, true, doors, {}, service::scheduleSource, { time }) { opened += "back" } }

    @Test fun `says what each week covers and how you stand`() {
        show()
        appears("Schedule")
        // You're at 41 %, and the second week ends at 50.
        assertTrue(has(hasText("Week 1 · Dec 21 – Dec 27") and hasText("Chapters 1–5") and hasText("Done")))
        assertTrue(has(hasText("Week 2 · Dec 28 – Jan 3") and hasText("Chapters 6–10") and hasText("This week")))
        assertTrue(has(hasText("Week 4 · Jan 11 – Jan 17") and hasText("Chapters 16–20") and !hasText("Done") and !hasText("This week") and !hasText("Catch up")))
        button("Change the schedule").assertExists()
    }

    @Test fun `a week you haven't finished in time says to catch up`() {
        changed { read -> read.copy(members = read.members.map { if (it.person.id == ME) it.copy(percent = 10.0) else it }) }
        show()
        until { has(hasText("Chapters 1–5") and hasText("Catch up")) }
    }

    @Test fun `without weeks it says whose it is to make them`() {
        changed { it.copy(starts = null, ends = null, weeks = emptyList()) }
        show()
        appears("Pick dates and split the book into weeks. Everyone gets a reminder the morning each week starts.")
        button("Add a schedule").assertExists()
    }

    @Test fun `who isn't a host sees only what there is`() {
        fun reader(read: BuddyRead) = read.copy(role = BuddyRole.Reader, members = listOf(service.buddy(ME, 41.0), service.buddy("ana", 62.5, BuddyRole.Host)))
        changed { reader(it).copy(weeks = emptyList()) }
        show()
        appears("No weekly schedule yet. The hosts can add one.")
        assertFalse(has(hasText("Change the schedule")) || has(hasText("Add a schedule")))
        changed { it.copy(starts = null, ends = null) }
        later { buddies.open("b-salt") }
        goes("Schedule")
    }

    @Test fun `an invitation doesn't ask for the days`() {
        changed { it.copy(joined = false, role = BuddyRole.Reader, invitedBy = "Ana Reyes", members = listOf(service.buddy(ME, joined = false), service.buddy("ana", 62.5, BuddyRole.Host))) }
        show()
        appears("You're invited")
        assertFalse(has(hasText("Schedule")))
    }

    @Test fun `who stops being a host loses the sheet, and is told`() {
        show()
        appears("Change the schedule")
        button("Change the schedule").press()
        appears("Split it again")
        changed { it.copy(role = BuddyRole.Reader, members = listOf(service.buddy(ME, 41.0), service.buddy("ana", 62.5, BuddyRole.Host))) }
        later { buddies.open("b-salt") }
        goes("Split it again")
        assertEquals("Only the hosts can change that.", notes.now.value?.text)
    }

    // Changing it

    private var there by mutableStateOf(true)
    private fun sheet(known: Boolean = true) {
        runBlocking { buddies.open("b-salt") }
        val read = service.buddyReads.first { it.id == "b-salt" }
        shows { if (there) ScheduleSheet(read, { service.scheduleSource("salt") }, buddies, "2026-12-31") { opened += "closed" } }
        appears(if (known) "Everyone gets a reminder" else "Finish by")
    }
    private val save get() = button("Save")

    @Test fun `where alerts come, the reminder needs no word about it`() {
        alerts = pretendAlerts(service, AlertState.On)
        sheet()
        assertTrue(has(says("Everyone gets a reminder the morning each week starts.")))
        assertFalse(has(says("can't alert you")))
    }

    @Test fun `starts with four weeks and splits them by chapter`() {
        changed { it.copy(starts = null, ends = null, weeks = emptyList()) }
        sheet()
        listOf("Start: Dec 31, 2026", "Finish by: Jan 27, 2027", "4 weeks, split by chapter. Everyone gets a reminder the morning each week starts.", "This phone can't alert you yet, so yours waits in your notifications.").forEach { assertTrue(it, has(says(it))) }
        button("Split it into weeks").press()
        appears("Week 4 · Jan 21 – Jan 27")
        week(1).performTextReplacement("The storm")
        page.everyTargetIsBigEnough()
        save.press()
        until { opened == listOf("closed") }
        assertEquals(listOf("setBuddySchedule b-salt 2026-12-31 2027-01-27 [The storm, Chapters 6–10, Chapters 11–15, Chapters 16–20]"), saved())
    }

    @Test fun `by page or percent when there are too few chapters`() {
        service.chapters = ChapterLists(text = List(3) { TextChapter("Part $it", it * 30.0) })
        service.pagesOfBooks = mapOf("salt" to 400)
        sheet()
        appears("4 weeks, split by page.")
        button("Split it again").press()
        page.onNode(hasSetTextAction() and hasText("Pages 1–100")).assertExists()
    }

    @Test fun `without either it says so`() {
        service.chapters = ChapterLists()
        sheet()
        appears("4 weeks, split by percent (this book has no chapter list yet).")
    }

    @Test fun `chapters that couldn't be asked aren't none`() {
        service.before = { if (it.startsWith("chapters")) throw BackendError(500, "XX000", "no") }
        sheet(known = false)
        appears("Couldn't load the book's chapters.")
        assertFalse(has(says("split by")))
        button("Split it again").assertIsNotEnabled()
        // The days alone can be saved all the same.
        save.assertIsEnabled()
        service.before = {}
        button("Try again").press()
        appears("4 weeks, split by chapter.")
        button("Split it again").assertIsEnabled()
    }

    @Test fun `other days take the weeks along, or have them split again`() {
        sheet()
        appears("Week 1 · Dec 21 – Dec 27")
        pickDay("Finish by", "January 20, 2027")
        appears("The dates changed. Split it again to fit them, or save the dates without weeks.")
        assertFalse(has(says("Week 1 ·")))
        // Back to what they were, they fit again.
        pickDay("Finish by", "January 17, 2027")
        appears("Week 1 · Dec 21 – Dec 27")
        pickDay("Finish by", "January 20, 2027")
        save.press()
        until { opened == listOf("closed") }
        assertEquals(listOf("setBuddySchedule b-salt 2026-12-21 2027-01-20 []"), saved())
    }

    @Test fun `a week says something, and not too much`() {
        sheet()
        week(2).performTextReplacement("  ")
        appears("Say what this week covers.")
        save.assertIsNotEnabled()
        week(2).performTextReplacement("x".repeat(81))
        appears("That's 81 characters. This can have 80.")
        save.assertIsNotEnabled()
        week(2).performTextReplacement(" To the fire ")
        save.assertIsEnabled().press()
        until { opened == listOf("closed") }
        assertEquals(listOf("setBuddySchedule b-salt 2026-12-21 2027-01-17 [Chapters 1–5, To the fire, Chapters 11–15, Chapters 16–20]"), saved())
    }

    @Test fun `what you typed stays when the phone turns`() {
        sheet()
        week(3).performTextReplacement("The letter")
        turn.emulateSavedInstanceStateRestore()
        appears("Everyone gets a reminder")
        page.onNode(hasSetTextAction() and hasText("The letter")).assertExists()
    }

    @Test fun `it can be cleared, and that's asked first`() {
        sheet()
        button("Clear the schedule").press()
        appears("The dates and weeks go, and so do the reminders.")
        assertTrue(saved().isEmpty())
        dialog("Clear").press()
        until { opened == listOf("closed") }
        assertEquals(listOf("setBuddySchedule b-salt null null []"), saved())
    }

    @Test fun `there's nothing to clear before there is one`() {
        changed { it.copy(starts = null, ends = null, weeks = emptyList()) }
        sheet()
        assertFalse(has(hasText("Clear the schedule")))
    }

    @Test fun `closing asks when something changed, and only then`() {
        sheet()
        called("Cancel").press()
        until { opened == listOf("closed") }
        opened.clear()
        page.runOnIdle { there = false }
        page.runOnIdle { there = true }
        appears("Everyone gets a reminder")
        week(1).performTextReplacement("The storm")
        called("Cancel").press()
        appears("Discard what you wrote?")
        assertTrue(opened.isEmpty())
    }

    @Test fun `what didn't save says so and stays`() {
        sheet()
        week(1).performTextReplacement("The storm")
        service.before = { if (it.startsWith("setBuddySchedule")) throw BackendError(403, "42501", "not_host", forReader = "Only the hosts can change that.") }
        save.press()
        appears("Only the hosts can change that.")
        page.onNode(hasSetTextAction() and hasText("The storm")).assertExists()
        assertTrue(opened.isEmpty())
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `a whole year fits, with large words`() {
        changed { it.copy(starts = "2026-12-21", ends = "2027-12-19", weeks = BuddySchedule.split("2026-12-21", "2027-12-19", pages = 900)) }
        sheet()
        appears("52 weeks at most, split by percent")
        appears("Week 52 · Dec 13 – Dec 19")
        page.everyTargetIsBigEnough()
    }
}
