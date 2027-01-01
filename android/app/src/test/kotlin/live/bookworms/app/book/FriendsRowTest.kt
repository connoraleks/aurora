package live.bookworms.app.book

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.EMMAS
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.friends.ROADS
import live.bookworms.app.friends.SharedBook
import live.bookworms.app.friends.buddy
import live.bookworms.app.friends.buddyRead
import live.bookworms.app.friends.noteOf
import live.bookworms.app.friends.withNotes
import live.bookworms.app.goals.Goals
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.TagStore
import live.bookworms.app.library.row
import live.bookworms.app.share.ForgetsFolders
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.timer.TimerModel
import live.bookworms.rules.NoteKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** What you and your friends sent each other about a book, on its page. */
class FriendsRowTest : OnPeople() {
    @get:Rule val folders = ForgetsFolders()
    private val led = mutableListOf<Any>()

    @Before fun notes() {
        service.withNotes()
        yours("reading", 41.0)
        service.details = BookDetails(pageCount = 272)
    }

    private fun yours(status: String?, percent: Double = 0.0) {
        service.book = BookRow("salt", "The Salt Road", authors = listOf("Ines Duarte"))
        service.books = listOfNotNull(status?.let { row("The Salt Road", it, percent, "Ines Duarte", id = "c1").let { it.copy(book = it.book.copy(id = "salt")) } })
    }

    private fun show(covers: Boolean = true) {
        val shelf = yourBooks
        val timer = TimerModel(service, notes) { time }
        val actions = BookActions(service, shelf, notes, timed = timer::logged) { "2026-12-31" }
        val adding = Adding(service, shelf, actions) { "2026-12-31" }
        val model = BookModel(service, shelf, "salt", notes = notes)
        val tags = TagStore(service, copies, ME)
        val goals = Goals(service, shelf, MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes), notes)
        val studio = PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME)
        val crowd = crowdOf(service, notes, led, covers, shelf.savedChanges) { time }
        shows { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { BookPage(model, actions, adding, timer, tags, goals, studio, crowd, {}, {}, back = {}, leave = {}) } }
        appears("Quotes")
    }

    private fun fold() = page.onNode(hasClickAction() and hasText("Friends"))
    private fun open() {
        show()
        fold().press()
        appears("Share with friends")
    }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun closed(words: String) = until { has(hasClickAction() and hasText("Friends") and hasText(words)) }

    @Test fun `closed it says what there is`() {
        show()
        closed("1 note waiting")
    }

    @Test fun `closed it says what you can do when there's nothing`() {
        service.notesToYou = emptyList()
        service.notesAhead = emptyList()
        service.notesByYou = emptyList()
        open()
        closed("Recommend or read together")
        appears("Recommend this to a friend, leave them a note that waits at a spot in the book, or read it together.")
    }

    @Test fun `first what waits, then what came, then what you sent`() {
        open()
        val words = listOf(
            "Ana Reyes left you a note", "Opens when you reach 63%.",
            "Leo Park left you a note at 20%", "That storm!", "Dec 30",
            "You left a note at 80% for Leo Park", "Wait for the letter.", "Waiting for Leo at 80% · 5 h ago",
            "You recommended this to Ana Reyes", "Ana has it in their library · Dec 29",
        )
        words.forEach(::appears)
        val places = words.map { page.onAllNodes(hasText(it), useUnmergedTree = true)[0].fetchSemanticsNode().positionInRoot.y }
        assertEquals(places.sorted(), places)
        assertFalse("nothing of Emma's", has(says("Trust me")))
    }

    @Test fun `who wrote it leads to their page`() {
        open()
        page.onAllNodes(hasClickAction() and hasContentDescription("Leo Park's page"))[0].press()
        assertEquals(listOf<Any>("person leo_reads"), led)
    }

    @Test fun `words are covered when you asked for that`() {
        service.notesToYou = listOf(service.noteOf("n", "leo", NoteKind.Spot, "Oh shit, that storm!", 20.0, reached = true))
        show(covers = true)
        fold().press()
        appears("that storm!")
        assertFalse(has(says("shit")))
    }

    @Test fun `taking yours back asks first and says who it's gone for`() {
        open()
        val take = page.onAllNodes(hasClickAction() and hasText("Take back"))
        assertEquals(2, take.fetchSemanticsNodes().size)
        take[0].press()
        appears("Take this back?")
        appears("It's deleted, and Leo won't see it anymore.")
        dialog("Take back").press()
        goes("Wait for the letter.")
        assertEquals(1, service.asked.count { it == "deleteFriendNote n-mine" })
        appears("You recommended this to Ana Reyes")
    }

    @Test fun `theirs can be removed or reported, by holding too`() {
        open()
        called("More for Leo Park's note").press()
        pick("Remove")
        appears("Remove this?")
        appears("It's deleted for both of you.")
        dialog("Cancel").press()
        goes("Remove this?")
        page.onNode(hasText("That storm!", substring = true)).performScrollTo().performTouchInput { longClick() }
        pick("Report")
        appears("Report note")
    }

    @Test fun `without words there's nothing to report`() {
        service.notesToYou = listOf(service.noteOf("n-bare", "leo"))
        open()
        appears("Leo Park thinks you'd like this")
        assertFalse(has(hasContentDescription("More for Leo Park's note")))
        page.onAllNodes(hasClickAction() and hasText("Remove"))[0].press()
        appears("Remove this?")
        dialog("Remove").press()
        goes("Leo Park thinks you'd like this")
    }

    @Test fun `what couldn't be taken away is still there and says so`() {
        open()
        service.before = { if (it.startsWith("deleteFriendNote")) throw BackendError(500, "XX000", "no") }
        page.onAllNodes(hasClickAction() and hasText("Take back"))[0].press()
        appears("Take this back?")
        dialog("Take back").press()
        appears("Couldn't remove that.")
        dialog("OK").press()
        goes("Couldn't remove that.")
        appears("Wait for the letter.")
    }

    @Test fun `a note opens when you get there, with the page still open`() {
        open()
        appears("Ana Reyes left you a note")
        service.notesAhead = emptyList()
        service.notesToYou += service.noteOf("n-wait", "ana", NoteKind.Spot, "Did you see it coming?", 62.5, reached = true, hoursAgo = 1)
        page.runOnIdle { yours("reading", 63.0); page.activity.lifecycleScope.launch { yourBooks.refresh() } }
        appears("Did you see it coming?")
        goes("Opens when you reach")
    }

    @Test fun `couldn't ask isn't nothing there`() {
        service.before = { if (it.startsWith("bookNotes")) throw BackendError(500, "XX000", "no") }
        show()
        fold().press()
        appears("Couldn't load these.")
        assertFalse(has(says("Recommend this to a friend")))
        assertFalse(has(says("Recommend or read together")))
        service.before = {}
        button("Try again").press()
        appears("That storm!")
        goes("Couldn't load these.")
    }

    private fun together() = service.run { service.buddyReads = listOf(buddyRead("b-salt", ROADS, buddy(ME, 41.0), buddy("ana", 62.5)), buddyRead("b-emma", EMMAS, buddy(ME), buddy("priya"))) }

    @Test fun `where you read it together comes first, and leads there`() {
        together()
        open()
        closed("1 note waiting")
        appears("With Ana · you're at 41%")
        assertFalse("the other book's isn't here", has(says("Priya")))
        page.onNode(hasClickAction() and hasText("With Ana · you're at 41%")).press()
        assertEquals(listOf<Any>("buddy read b-salt"), led)
        val (read, note) = listOf("With Ana · you're at 41%", "Ana Reyes left you a note").map { page.onAllNodes(hasText(it), useUnmergedTree = true)[0].fetchSemanticsNode().positionInRoot.y }
        assertTrue(read < note)
    }

    @Test fun `closed it says so when nothing waits`() {
        together()
        service.notesAhead = emptyList()
        show()
        closed("Buddy read")
    }

    @Test fun `you answer here too`() {
        service.notesAhead = emptyList()
        service.buddyReads = listOf(service.run { buddyRead("b-salt", ROADS, buddy(ME, 41.0, joined = false), buddy("ana", 62.5), invitedBy = "Ana Reyes") })
        open()
        appears("Ana Reyes invited you")
        called("Join, The Salt Road").press()
        appears("With Ana · you're at 41%")
    }

    @Test fun `buddy reads that couldn't be asked aren't none`() {
        service.notesToYou = emptyList()
        service.notesAhead = emptyList()
        service.notesByYou = emptyList()
        service.before = { if (it == "buddyReads") throw BackendError(500, "XX000", "no") }
        show()
        fold().press()
        appears("Couldn't load these.")
        assertFalse(has(says("Recommend this to a friend")))
        assertFalse(has(says("Recommend or read together")))
        together()
        service.before = {}
        button("Try again").press()
        appears("With Ana · you're at 41%")
        goes("Couldn't load these.")
    }

    @Test fun `it's shared with where you are`() {
        open()
        button("Share with friends").press()
        assertEquals(listOf<Any>(SharedBook("salt", "The Salt Road", 41.0)), led)
    }

    @Test fun `and from the end when you're done`() {
        yours("finished", 100.0)
        open()
        button("Share with friends").press()
        assertEquals(listOf<Any>(SharedBook("salt", "The Salt Road", 100.0)), led)
    }

    @Test fun `without a place when you haven't begun`() {
        yours("want_to_read")
        open()
        button("Share with friends").press()
        assertEquals(listOf<Any>(SharedBook("salt", "The Salt Road")), led)
    }

    @Test fun `a book that isn't yours has it too`() {
        yours(null)
        service.notesAhead = emptyList()
        service.notesToYou = listOf(service.noteOf("n-rec", "ana", words = "So you."))
        open()
        closed("1 from a friend")
        appears("Ana Reyes thinks you'd like this")
        button("Share with friends").press()
        assertEquals(listOf<Any>(SharedBook("salt", "The Salt Road")), led)
    }

    @Test fun `when nobody has it you can recommend it`() {
        service.notesToYou = emptyList()
        show()
        appears("None of your friends or clubs have this one yet.")
        button("Recommend").press()
        assertEquals(listOf<Any>(SharedBook("salt", "The Salt Road", 41.0)), led)
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `everything is big enough with large words`() {
        service.notesToYou += service.noteOf("n-long", "leo", NoteKind.Spot, "a".repeat(280), 10.0, reached = true)
        open()
        page.everyTargetIsBigEnough()
    }
}
