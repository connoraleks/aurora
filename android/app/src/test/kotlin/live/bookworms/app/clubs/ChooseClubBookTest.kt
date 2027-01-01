package live.bookworms.app.clubs

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.test.espresso.Espresso
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ComicPage
import live.bookworms.app.data.FoundComics
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.row
import live.bookworms.app.search.SearchModel
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Finding the book a club reads, now or next. Tidewater reads The Salt Road, then Dune, and has read Persuasion. */
class ChooseClubBookTest : OnClubs() {
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, "tide") { ZoneOffset.UTC } }
    private val reads by lazy { ClubReads(service, yourClubs, model, "tide", notes) { "2026-12-31" } }
    private val finder by lazy { SearchModel(service, copies, ME) }
    private val adding by lazy { Adding(service, yourBooks, BookActions(service, yourBooks, notes)) }

    private val dune = ClubBook("cb-dune", SpaceBook("dune", "Dune", listOf("Frank Herbert")), current = false)
    private val saga = ComicSeries("33", "Saga (2012)", issueCount = 3, kind = "issue")
    private fun issue(number: Int) = ComicIssue("s$number", "33", "Saga (2012)", "$number", number.toDouble(), "Saga (2012) #$number", kind = "issue")

    init {
        tide { it.copy(books = it.books + dune) }
        service.books += listOf(row("Emma", "want_to_read"), row("Persuasion", "finished", id = "p").let { it.copy(book = it.book.copy(id = "b-Persuasion")) })
        service.found = { query ->
            when (query) {
                "circe" -> listOf(FoundBook("Circe", authors = listOf("Madeline Miller"), publishedYear = 2018, pageCount = 393, openLibraryId = "OL1W", knownReaders = 2, googleBooksId = "g1"))
                "dune" -> listOf(FoundBook("Dune", authors = listOf("Frank Herbert"), openLibraryId = "OL2W"))
                else -> emptyList()
            }
        }
        service.foundComics = { if (it == "saga") FoundComics(listOf(saga), listOf(issue(12))) else FoundComics() }
        service.issues = listOf(ComicPage(listOf(issue(1), issue(2)), hasMore = true), ComicPage(listOf(issue(3))))
    }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun show(now: Boolean) {
        onClubs {
            var open by rememberSaveable { mutableStateOf(true) }
            val known by model.page.collectAsState()
            LaunchedEffect(model) { model.load() }
            if (open && known.club != null) ChooseClubBookSheet("tide", now, model, reads, Pickers(yourBooks, finder, adding, service)) {
                opened += "closed"
                open = false
            }
        }
        appears("Choose the club's book")
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun row(title: String) = page.onNode(hasClickAction() and hasText(title) and !hasSetTextAction())
    private fun type(words: String, box: String = BOOKS) = page.onNode(hasSetTextAction() and hasText(box)).performTextReplacement(words)
    private fun segment(name: String) = page.onNode(isSelectable() and hasText(name))
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun sent() = service.asked.filter { it.startsWith("addTo") || it.startsWith("addComic") || "ClubBook" in it }
    private val club get() = service.clubPages.getValue("tide")
    private fun closed() = until { "closed" in opened }

    /** Finds Circe, and goes on to where it goes. */
    private fun circe() {
        type("circe")
        appears("2018")
        row("Circe").press()
        appears(CHOOSE)
    }

    @Test fun `a book that was found goes up next`() {
        show(now = false)
        circe()
        assertTrue(has(isHeading() and hasText("Circe")))
        for (words in listOf("Madeline Miller", "2018 · 393 pages", "2 people you know have this")) assertTrue(words, has(says(words)))
        assertTrue("nothing is saved by looking", sent().isEmpty())
        page.everyTargetIsBigEnough()
        button(CHOOSE).press()
        closed()
        assertEquals(listOf("addToCatalog Circe", "chooseClubBook tide cat-Circe next"), sent())
        assertEquals("The Salt Road", club.current?.book?.title)
    }

    @Test fun `reading now ends what the club reads, so it asks`() {
        show(now = false)
        circe()
        segment("Reading now").press()
        appears("This becomes the club's current read, and The Salt Road moves to finished books.")
        button(CHOOSE).press()
        appears("Replace The Salt Road?")
        assertTrue(has(says("The Salt Road moves to the club's finished books.")))
        dialog("Cancel").press()
        goes("Replace The Salt Road?")
        assertTrue(sent().isEmpty())
        button(CHOOSE).press()
        appears("Replace The Salt Road?")
        dialog("Replace it").press()
        closed()
        assertEquals("chooseClubBook tide cat-Circe now", sent().last())
        assertEquals("The Salt Road", club.finished.first().book.title)
    }

    @Test fun `or up next after all`() {
        show(now = false)
        circe()
        segment("Reading now").press()
        button(CHOOSE).press()
        appears("Replace The Salt Road?")
        dialog("Add to Up next instead").press()
        closed()
        assertEquals("chooseClubBook tide cat-Circe next", sent().last())
        assertEquals("The Salt Road", club.current?.book?.title)
    }

    @Test fun `who came to replace it isn't asked again`() {
        show(now = true)
        circe()
        appears("The Salt Road moves to finished books.")
        button(CHOOSE).press()
        closed()
        assertEquals("chooseClubBook tide cat-Circe now", sent().last())
    }

    @Test fun `but is when another admin started something else meanwhile`() {
        show(now = true)
        circe()
        tide { club -> club.copy(books = listOf(dune.copy(current = true)), finished = club.books.filter { it.current }.map { it.copy(current = false) } + club.finished) }
        button(CHOOSE).press()
        appears("The club is reading Dune now. Try again.")
        appears("This becomes the club's current read, and Dune moves to finished books.")
        button(CHOOSE).press()
        appears("Replace Dune?")
        assertTrue(asked("chooseClubBook").isEmpty())
        dialog("Replace it").press()
        closed()
        assertEquals(listOf("chooseClubBook tide cat-Circe now"), asked("chooseClubBook"))
        assertEquals("and the catalog is asked once", listOf("addToCatalog Circe"), asked("addToCatalog"))
    }

    @Test fun `the club's first book replaces none`() {
        tide { it.copy(books = emptyList()) }
        show(now = true)
        circe()
        appears("This becomes the club's current read.")
        button(CHOOSE).press()
        closed()
        assertEquals("chooseClubBook tide cat-Circe now", sent().last())
    }

    @Test fun `yours are there before you type, and one of them is known already`() {
        show(now = false)
        appears("In your library")
        for (title in listOf("The Salt Road", "Emma", "Persuasion")) row(title).assertExists()
        row("Emma").press()
        appears(CHOOSE)
        assertTrue(has(hasText("In your Library")))
        button(CHOOSE).press()
        closed()
        assertEquals(listOf("chooseClubBook tide book-Emma next"), sent())
    }

    @Test fun `what the club reads can't be chosen again`() {
        show(now = false)
        appears("In your library")
        row("The Salt Road").press()
        appears("The club is reading this.")
        assertFalse(has(hasText(CHOOSE)))
        assertFalse(has(isSelectable()))
    }

    @Test fun `one that waits already can only be read now, whoever found it`() {
        show(now = false)
        type("dune")
        appears("Frank Herbert")
        row("Dune").press()
        appears("Already up next.")
        button(CHOOSE).assertIsNotEnabled()
        segment("Reading now").press()
        goes("Already up next.")
        button(CHOOSE).assertIsEnabled().press()
        appears("Replace The Salt Road?")
        dialog("Replace it").press()
        closed()
        assertEquals("the club's own book, and not a second Dune", listOf("startClubBook cb-dune null"), sent())
    }

    @Test fun `one it has read is read again`() {
        show(now = false)
        appears("In your library")
        row("Persuasion").press()
        appears("The club has read this.")
        button(CHOOSE).assertIsEnabled().press()
        closed()
        assertEquals(listOf("chooseClubBook tide b-Persuasion next"), sent())
    }

    @Test fun `the arrow goes back to what was found, and so does Back`() {
        show(now = false)
        assertFalse(has(hasContentDescription("Back")))
        circe()
        called("Back").press()
        appears("2018")
        // What you typed is still there, and the keyboard stays away from what was found.
        page.onNode(hasSetTextAction() and hasText("circe")).assertIsNotFocused()
        row("Circe").press()
        appears(CHOOSE)
        page.runOnUiThread { Espresso.pressBackUnconditionally() }
        goes(CHOOSE)
        appears("2018")
        called("Cancel").press()
        closed()
        assertEquals(1, asked("searchBooks circe").count { "quick" !in it })
    }

    @Test fun `a book nobody knows is typed in, and isn't lost by a tap`() {
        show(now = false)
        type("our own zine")
        appears("No books match.")
        button(HAND).press()
        appears("Use this book")
        assertTrue("the words you looked for are its title", has(hasSetTextAction() and hasText("Title") and hasText("our own zine")))
        page.onNode(hasSetTextAction() and hasText("Author")).performTextReplacement(" Sam Rivers ")
        button("Use this book").press()
        appears(CHOOSE)
        called("Cancel").press()
        appears("Discard what you wrote?")
        dialog("Keep writing").press()
        button(CHOOSE).press()
        closed()
        assertEquals(listOf("addToCatalog our own zine", "chooseClubBook tide cat-our own zine next"), sent())
        assertEquals(listOf("Sam Rivers"), service.catalog.getValue("cat-our own zine").authors)
    }

    @Test fun `by hand it needs a title`() {
        show(now = false)
        button(HAND).press()
        appears("Use this book")
        button("Use this book").assertIsNotEnabled()
        called("Cancel").press()
        closed()
    }

    @Test fun `an issue of a comic`() {
        show(now = false)
        segment("Comics").press()
        type("saga", COMICS)
        appears("Saga (2012) #12")
        assertFalse(has(hasText(HAND)))
        row("3 issues").press()
        appears("Saga (2012) #2")
        assertTrue(has(isHeading() and hasText("Saga (2012)")))
        button("More issues").press()
        appears("Saga (2012) #3")
        goes("More issues")
        row("Saga (2012) #3").press()
        appears(CHOOSE)
        called("Back").press()
        appears("Saga (2012) #1")
        called("Back").press()
        appears("Saga (2012) #12")
        row("Saga (2012) #12").press()
        appears(CHOOSE)
        button(CHOOSE).press()
        closed()
        assertEquals(listOf("addComic s12", "chooseClubBook tide comic-s12 next"), sent())
    }

    @Test fun `a series that doesn't load, and a comic nobody knows`() {
        service.before = { if (it.startsWith("comicIssues")) throw BackendError(503, "busy", "The comic database is busy. Try again in a minute.") }
        show(now = false)
        segment("Comics").press()
        type("xyzzy", COMICS)
        appears("No series found.")
        type("saga", COMICS)
        appears("Saga (2012) #12")
        row("3 issues").press()
        appears("Try again")
        service.before = {}
        button("Try again").press()
        appears("Saga (2012) #2")
    }

    @Test fun `each step is as you left it when the phone turns`() {
        show(now = false)
        circe()
        segment("Reading now").press()
        turn.emulateSavedInstanceStateRestore()
        appears("The Salt Road moves to finished books.")
        button(CHOOSE).press()
        appears("Replace The Salt Road?")
        turn.emulateSavedInstanceStateRestore()
        appears("Replace The Salt Road?")
        dialog("Cancel").press()
        called("Back").press()
        appears("2018")
        turn.emulateSavedInstanceStateRestore()
        assertTrue(has(hasSetTextAction() and hasText("circe")))
        segment("Comics").press()
        type("saga", COMICS)
        appears("Saga (2012) #12")
        row("3 issues").press()
        appears("Saga (2012) #2")
        turn.emulateSavedInstanceStateRestore()
        appears("Saga (2012) #2")
        row("Saga (2012) #2").press()
        turn.emulateSavedInstanceStateRestore()
        appears(CHOOSE)
        called("Back").press()
        called("Back").press()
        segment("Books").press()
        type("")
        button(HAND).press()
        appears("Use this book")
        page.onNode(hasSetTextAction() and hasText("Author")).performTextReplacement("Sam")
        turn.emulateSavedInstanceStateRestore()
        appears("Use this book")
        assertTrue(has(hasSetTextAction() and hasText("Sam")))
    }

    @Test fun `what couldn't be saved says so, and goes the next time`() {
        show(now = false)
        circe()
        for ((part, error, words) in listOf(
            Triple("addToCatalog", BackendError(500, "XX000", "no"), FAILED), Triple("addToCatalog", lost, BookActions.OFFLINE),
            Triple("chooseClubBook", BackendError(500, "XX000", "no"), FAILED), Triple("chooseClubBook", lost, BookActions.OFFLINE),
        )) {
            service.before = { if (it.startsWith(part)) throw error }
            button(CHOOSE).press()
            appears(words)
            button(CHOOSE).assertIsEnabled()
        }
        service.before = {}
        button(CHOOSE).press()
        closed()
        assertEquals("cat-Circe", club.upNext.first().book.id)
    }

    @Test fun `without a connection the search says so, and yours can still be picked`() {
        service.before = { if (it.startsWith("search")) throw lost }
        show(now = false)
        type("emma")
        appears("Book search isn't responding.")
        row("Emma").press()
        appears(CHOOSE)
    }

    @Test fun `who isn't an admin anymore hears it`() {
        show(now = false)
        circe()
        tide { it.copy(role = ClubRole.Member) }
        service.before = { if (it.startsWith("chooseClubBook")) throw BackendError(403, "42501", "no") }
        button(CHOOSE).press()
        appears("Only club admins can set the club's books.")
    }

    @Test fun `it goes on when you leave, and says so when it failed`() {
        val held = CompletableDeferred<Unit>()
        show(now = false)
        circe()
        service.before = {
            if (it.startsWith("chooseClubBook")) {
                held.await()
                throw BackendError(500, "XX000", "no")
            }
        }
        button(CHOOSE).press()
        until { asked("chooseClubBook").size == 1 }
        assertFalse("nothing else can be picked meanwhile", has(hasText(CHOOSE) and hasClickAction()))
        called("Cancel").press()
        closed()
        held.complete(Unit)
        until { notes.now.value?.text == FAILED }
    }

    @Config(fontScale = 2f)
    @Test fun `everything can be read and reached at the largest text`() {
        show(now = false)
        circe()
        page.everyTargetIsBigEnough()
        segment("Reading now").press()
        button(CHOOSE).press()
        appears("Replace The Salt Road?")
    }

    private companion object {
        const val BOOKS = "Search for the club's book"
        const val COMICS = "Search for a comic"
        const val CHOOSE = "Choose for the club"
        const val HAND = "Can't find it? Add it by hand"
        const val FAILED = "Couldn't save that book. Try again."
    }
}
