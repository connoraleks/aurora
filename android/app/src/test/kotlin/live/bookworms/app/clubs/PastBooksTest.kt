package live.bookworms.app.clubs

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Pickers
import live.bookworms.app.search.SearchModel
import live.bookworms.rules.ClubRole
import live.bookworms.rules.FoundBook
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.SharedBook
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** "Add past books": what the club read before it came here, or outside it. */
class PastBooksTest : OnClubs() {
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, "tide") }
    private val reads by lazy { ClubReads(service, yourClubs, model, "tide", notes) { TODAY } }
    private val finder by lazy { SearchModel(service, copies, ME) }

    init {
        tide { it.copy(books = it.books + ClubBook("cb-dune", SpaceBook("dune", "Dune", listOf("Frank Herbert")), current = false)) }
        // One the club has in another edition, and two it may have read.
        service.rooms += "tide" to service.rooms.getValue("tide").copy(shared = listOf(
            SharedBook(SpaceBook("s-emma", "EMMA"), listOf(ME, "ana")), SharedBook(SpaceBook("s-circe", "Circe", listOf("Madeline Miller")), listOf(ME, "ana", "leo")), SharedBook(SpaceBook("s-saga", "Low Tide", listOf("Wren Aldous")), listOf("ana", "leo")),
        ))
        service.found = { query ->
            when (query) {
                "miller" -> listOf(
                    FoundBook("Circe", authors = listOf("Madeline Miller"), publishedYear = 2018, openLibraryId = "OL1W"), FoundBook("The Song of Achilles", authors = listOf("Madeline Miller"), publishedYear = 2011, openLibraryId = "OL5W"),
                )
                "road" -> listOf(FoundBook("The Salt Road", authors = listOf("Ines Duarte"), openLibraryId = "OL8W"), FoundBook("Ulysses!", openLibraryId = "OL9W"), FoundBook("Dune", authors = listOf("Frank Herbert"), openLibraryId = "OL2W"), FoundBook("Dune", authors = listOf("Somebody Else"), openLibraryId = "OL3W"))
                "salt" -> listOf(FoundBook("The Salt Road", authors = listOf("Ines Duarte"), openLibraryId = "OL8W"), FoundBook("The Salt Road", authors = listOf("Somebody Else"), openLibraryId = "OL4W"))
                else -> Regex("book (\\d+)").matchEntire(query)?.let { listOf(FoundBook("Number ${it.groupValues[1]}", openLibraryId = "OLN${it.groupValues[1]}")) }.orEmpty()
            }
        }
    }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun show() {
        onClubs {
            var open by rememberSaveable { mutableStateOf(true) }
            val known by model.page.collectAsState()
            LaunchedEffect(model) { model.load() }
            if (open && known.club != null) PastBooksSheet("tide", model, reads, Pickers(yourBooks, finder, adding, service), TODAY) {
                opened += "closed"
                open = false
            }
        }
        appears(INTRO)
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun type(words: String) = page.onNode(hasSetTextAction()).performTextReplacement(words)
    private fun sent(part: String = "addPastBooks") = service.asked.filter { it.startsWith(part) }
    private fun closed() = until { "closed" in opened }
    private fun find(words: String, title: String) {
        type(words)
        until { has(hasContentDescription("Pick $title") and hasClickAction()) }
    }

    /** Opens the list called [name] of this book, and picks from it. */
    private fun choose(name: String, was: String, choice: String) {
        page.onNode(hasClickAction() and hasContentDescription("$name: $was")).press()
        until { has(hasScrollToNodeAction()) }
        page.onNode(hasScrollToNodeAction()).performScrollToNode(hasText(choice))
        dialog(choice).press()
        until { has(hasContentDescription("$name: $choice")) }
    }

    @Test fun `what several of you have read comes first, and is picked with a tap`() {
        show()
        appears("Several of you have read these. Was it as a club?")
        for (words in listOf("Circe", "3 of you have read it", "Low Tide", "Two of you have read it")) assertTrue(words, has(says(words)))
        assertFalse("the club has it, in another edition", has(says("EMMA")))
        page.onNode(hasSetTextAction()).assertIsNotFocused()
        assertFalse("there's nothing to add yet", has(says("On their way to the shelf")))
        page.everyTargetIsBigEnough()
        called("Pick Circe").press()
        appears("On their way to the shelf")
        appears("Say when the club read each one, if you remember.")
        assertFalse("it's among the picked ones now", has(hasContentDescription("Pick Circe")))
        assertTrue(has(hasContentDescription("Pick Low Tide")))
        page.everyTargetIsBigEnough()
        called("Leave out Circe").press()
        goes("On their way to the shelf")
        appears("3 of you have read it")
        assertTrue(sent().isEmpty())
    }

    @Test fun `what's picked goes on the shelf, with when the club read it`() {
        show()
        find("miller", "The Song of Achilles")
        called("Pick The Song of Achilles").press()
        // Ready for the next one.
        until { page.onAllNodes(hasSetTextAction() and hasText("miller")).fetchSemanticsNodes().isEmpty() }
        appears("Add 1 book")
        called("Pick Circe").press()
        appears("Add 2 books")
        assertFalse("a month needs its year", has(says("Month, Circe")))
        choose("Year, Circe", "Not sure", "2024")
        choose("Month, Circe", "Just the year", "March")
        choose("Year, The Song of Achilles", "Not sure", "1998")
        page.everyTargetIsBigEnough()
        button("Add 2 books").press()
        closed()
        assertNull(notes.now.value)
        assertEquals("a found one goes in the catalog only now", listOf("addToCatalog The Song of Achilles"), sent("addToCatalog"))
        assertEquals(listOf("addPastBooks tide cat-The Song of Achilles 1998, s-circe Mar 2024"), sent())
        val club = model.page.value.club!!
        assertEquals(ReadWhen(2024, 3), club.finished.first { it.book.id == "s-circe" }.read)
    }

    @Test fun `this year's months go up to now, and one that hasn't come goes with its year`() {
        show()
        called("Pick Circe").press()
        choose("Year, Circe", "Not sure", "2026")
        choose("Month, Circe", "Just the year", "March")
        choose("Year, Circe", "2026", "2027")
        until { has(hasContentDescription("Month, Circe: Just the year")) }
        page.onNode(hasClickAction() and hasContentDescription("Month, Circe: Just the year")).press()
        appears("February")
        assertFalse(has(hasText("March")))
        dialog("February").press()
        choose("Year, Circe", "2027", "Not sure")
        goes("Month, Circe")
        button("Add 1 book").press()
        closed()
        assertEquals(listOf("addPastBooks tide s-circe -"), sent())
    }

    @Test fun `a book the club has says where, in any edition, and one that's picked too`() {
        show()
        find("road", "Dune")
        for (words in listOf("Reading now", "On the shelf")) assertTrue(words, has(says(words)))
        for (title in listOf("The Salt Road", "Ulysses!")) assertFalse(title, has(hasContentDescription("Pick $title")))
        assertEquals("one that waits can be, and so can a namesake", 2, page.onAllNodes(hasContentDescription("Pick Dune") and hasClickAction()).fetchSemanticsNodes().size)
        type("miller")
        until { has(hasContentDescription("Pick The Song of Achilles")) }
        called("Pick Circe").press()
        appears("Add 1 book")
        type("miller")
        appears("Picked")
        assertFalse(has(hasContentDescription("Pick Circe")))
        page.onAllNodes(hasContentDescription("Leave out Circe"))[0].press()
        goes("Add 1 book")
        appears("2018")
        assertTrue(has(hasContentDescription("Pick Circe")))
    }

    @Test fun `another writer's book of the same name is another book`() {
        show()
        find("salt", "The Salt Road")
        assertTrue("the club reads the other one", has(says("Reading now")))
        called("Pick The Salt Road").press()
        appears("Add 1 book")
        find("road", "Dune")
        page.onAllNodes(hasContentDescription("Pick Dune") and hasClickAction())[0].press()
        appears("Add 2 books")
        find("road", "Dune")
        page.onAllNodes(hasContentDescription("Pick Dune") and hasClickAction())[0].press()
        appears("Add 3 books")
    }

    @Test fun `fifty at once, and no more`() {
        show()
        for (i in 1..50) {
            find("book $i", "Number $i")
            called("Pick Number $i").press()
        }
        appears("Add 50 books")
        find("book 51", "Number 51")
        called("Pick Number 51").press()
        appears("That's 50 books.")
        appears("Add these first, then pick more.")
        dialog("OK").press()
        assertTrue(has(says("Add 50 books")))
    }

    @Test fun `when the answer is lost the club is asked before it's said to have failed`() {
        show()
        called("Pick Circe").press()
        service.after = { if (it.startsWith("addPastBooks")) throw BackendError(504, "timeout", "") }
        button("Add 1 book").press()
        closed()
        assertEquals(1, sent().size)
    }

    @Test fun `what the database knows the club has already isn't said to be added`() {
        show()
        called("Pick Circe").press()
        called("Pick Low Tide").press()
        // Another admin was quicker.
        tide { it.copy(finished = it.finished + ClubBook("cb-circe", SpaceBook("s-circe", "Circe", listOf("Madeline Miller")), current = false)) }
        button("Add 2 books").press()
        closed()
        until { notes.now.value?.text == "The club had one of these already. That one stays as it was." }
    }

    @Test fun `when it didn't work it says so, and all of it is still there`() {
        show()
        called("Pick Circe").press()
        choose("Year, Circe", "Not sure", "2024")
        service.before = { if (it.startsWith("addPastBooks")) throw BackendError(500, "XX000", "no") }
        button("Add 1 book").press()
        appears("Couldn't add them. Try again.")
        assertTrue(has(hasContentDescription("Year, Circe: 2024")))
        service.before = {}
        button("Add 1 book").press()
        closed()
        assertEquals("addPastBooks tide s-circe 2024", sent().last())
    }

    @Test fun `who isn't an admin anymore is told`() {
        show()
        called("Pick Circe").press()
        tide { it.copy(role = ClubRole.Member) }
        button("Add 1 book").press()
        appears("Only the owner and admins can change the club's shelf.")
    }

    @Test fun `it asks before what you picked is lost`() {
        show()
        called("Pick Circe").press()
        called("Cancel").press()
        appears("Leave without adding this book?")
        dialog("Keep picking").press()
        called("Pick Low Tide").press()
        called("Cancel").press()
        appears("Leave without adding these books?")
        dialog("Leave").press()
        closed()
        assertTrue(sent().isEmpty())
    }

    @Test fun `while it's being added it can be left without a question`() {
        show()
        called("Pick Circe").press()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addPastBooks")) answer.await() }
        button("Add 1 book").press()
        until { sent().isNotEmpty() }
        called("Cancel").press()
        closed()
        answer.complete(Unit)
        until { model.page.value.club!!.finished.any { it.book.id == "s-circe" } }
    }

    @Test fun `what you picked is there when the phone has turned`() {
        show()
        called("Pick Circe").press()
        choose("Year, Circe", "Not sure", "2024")
        turn.emulateSavedInstanceStateRestore()
        appears("Add 1 book")
        assertTrue(has(hasContentDescription("Year, Circe: 2024")))
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    fun `with large text on a small phone all of it is there`() {
        show()
        called("Pick Circe").press()
        choose("Year, Circe", "Not sure", "2024")
        page.everyTargetIsBigEnough()
        button("Add 1 book").press()
        closed()
    }

    private companion object {
        const val TODAY = "2027-02-10"
        const val INTRO = "Books the club read before Book Worms, or outside it. They go on the club's shelf, and nobody gets an alert."
    }
}
