package live.bookworms.app.search

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FoundComics
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.EMMA
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.LendingDoors
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.SALT
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.messages.MessageDoors
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.Author
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.FriendBook
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SearchScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        books = listOf(row("Saga of the Volsungs", "finished", author = "Anon", id = "c1"), row("Emma", "want_to_read", author = "Jane Austen", id = "c2"))
        found = { q ->
            if (!"saga".startsWith(q)) emptyList() else listOf(
                FoundBook("Saga Land", authors = listOf("Richard Fidler", "Kári Gíslason"), publishedYear = 2017, openLibraryId = "OL2W"),
                FoundBook("The Sagas of Icelanders", authors = listOf("Jane Smiley"), googleBooksId = "g1", knownReaders = 2),
            )
        }
        foundAuthors = { q -> if (q.startsWith("sag")) listOf(Author("Françoise Sagan", "OL1A", years = "1935–2004", topWork = "Bonjour tristesse")) else emptyList() }
        foundSeries = { q -> if (q.startsWith("saga")) listOf(volsungs) else emptyList() }
        foundComics = { q ->
            if (!q.startsWith("saga")) FoundComics(emptyList(), emptyList())
            else FoundComics(listOf(saga), if (q == "saga 12") listOf(issue) else emptyList())
        }
    }
    private val volsungs = BookSeries("sagas of old", "Sagas of Old", "Anon", 4, listOf(BookSeries.Cover("Saga of the Volsungs")))
    private val saga = ComicSeries("33", "Saga (2012)", "Image Comics", 2012, null, 72, "issue")
    private val issue = ComicIssue("7", "33", "Saga (2012)", "12", 12.0, "Saga (2012) #12", storeDate = "2013-04-10", kind = "issue")
    private val notes = Notes()
    private lateinit var shelf: ShelfModel
    private lateinit var actions: BookActions
    private val opened = mutableListOf<Any>()
    private val toTop = mutableIntStateOf(0)
    private val ready = mutableStateOf<String?>(null)
    private val counted = Counted(Screen.Search)

    private val copies = copiesHere()
    private val clubs by lazy { ClubStore(service, copies, ME, notes) { NOON } }
    private val friends by lazy { FriendStore(service, copies, ME, notes) { NOON } }

    private fun show(put: (@Composable () -> Unit) -> Unit = page::setContent) {
        shelf = ShelfModel(service, copies, ME)
        actions = BookActions(service, shelf, notes) { "2026-12-29" }
        val adding = Adding(service, shelf, actions) { "2026-12-29" }
        val model = SearchModel(service, copies, ME)
        put {
            BookWormsTheme {
                CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp()), LocalCounts provides counted) {
                    SearchScreen(model, shelf, adding, notes, SearchDoors(opened::add, opened::add, opened::add, opened::add, opened::add, opened::add) { opened += "club $it" }, friends, PeopleDoors({ opened += "person $it" }, opened::add, opened::add, { _, _ -> }, {}, { _, _ -> }, {}, LendingDoors({}, {}, {}, {}), { _, _ -> }, MessageDoors({}, { opened += "write to ${it.id}" })), clubs, "sam", toTop.intValue, ready.value) { ready.value = null }
                }
            }
        }
        page.waitForIdle()
    }

    private fun Int.dp() = androidx.compose.ui.unit.Dp(toFloat())
    private val box get() = page.onNode(hasSetTextAction() and !hasText("Title") and !hasText("Author"))
    private fun type(words: String, waitFor: String) {
        box.performTextInput(words)
        appears(waitFor)
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun says(words: String) = page.onNodeWithText(words).inView().assertIsDisplayed()
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun SemanticsNodeInteraction.inView(): SemanticsNodeInteraction {
        page.waitForIdle()
        var over = fetchSemanticsNode().parent
        while (over != null && SemanticsActions.ScrollBy !in over.config) over = over.parent
        return if (over == null) this else performScrollTo()
    }

    private fun scope(name: String) {
        button(name).inView().performClick()
        page.waitForIdle()
    }

    // Before you type

    @Test fun `each scope says what it looks through`() {
        show()
        heading("Search").assertIsDisplayed()
        button("Top Results").assertIsSelected()
        heading("Recent").assertDoesNotExist()
        scope("Books")
        says("Search by title, author or ISBN. Tap a book to see its page before you add it.")
        button("Can't find it? Add it by hand").assertIsDisplayed()
        scope("Series")
        says("Search series by name. Tap one to see every book in order, yours marked.")
        scope("Comics")
        says("Search comics by series, or series and issue: Saga, Saga 12, Batman 2016.")
        scope("Authors")
        says("Search authors by name. Tap one to see their books, yours first.")
        page.everyTargetIsBigEnough()
    }

    @Test fun `there are other ways to add a book`() {
        show()
        heading("Add another way").assertIsDisplayed()
        button("Import from Goodreads and more").performClick()
        assertEquals("Import", opened.single().toString())
        button("Add a book by hand").performClick()
        appears("Add to my library")
        page.everyTargetIsBigEnough()
    }

    // People

    @Test fun `people are among the top results, and say where you stand`() {
        service.withPeople()
        service.people = service.people.map { if (it.person.id in listOf("ana", "ines", "priya")) it.copy(person = it.person.copy(displayName = "${it.person.id} Vale")) else it }
        show()
        type("vale", waitFor = "Person · Friend request")
        says("Person · Friend")
        says("Person · @priya_reads")
        named("Add priya Vale").inView().performClick()
        appears("Requested")
        named("Accept ines Vale").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "ines" in service.friendIds }
        assertTrue("priya" in service.youAsked)
        page.everyTargetIsBigEnough()
        button("ana Vale").inView().performClick()
        assertEquals("person ana_reads", opened.last())
    }

    @Test fun `before you type it shows what your friends are reading, each book once`() {
        service.withPeople()
        service.friendsLogs = listOf(
            FriendLog("leo", SALT, 20.0, before(60), 9), FriendLog("ana", SALT, 62.5, before(120), 8), FriendLog("ana", EMMA, 100.0, before(130), 7), FriendLog("ana", EMMA, 90.0, before(140), 6),
            FriendLog("zed", FriendBook("low", "Low Tide", "Tom Hale"), 10.0, before(150), 5),
        )
        show()
        appears("Your friends are reading")
        page.everyTargetIsBigEnough()
        for (gone in listOf("Emma", "Low Tide")) page.onNode(hasContentDescription(gone, substring = true)).assertDoesNotExist()
        named("The Salt Road, Leo Park").inView().performClick()
        assertEquals("salt", opened.last())
        scope("Books")
        goes("Your friends are reading")
    }

    @Test fun `and nothing of it when they're in no book`() {
        service.withPeople()
        service.friendsLogs = emptyList()
        show()
        appears("Add another way")
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.any { it.startsWith("friendLogs") } }
        page.waitForIdle()
        page.onNode(hasText("Your friends are reading")).assertDoesNotExist()
    }

    @Test fun `people have a list of their own`() {
        service.withPeople()
        show()
        scope("People")
        type("an", waitFor = "Ana Reyes")
        heading("People").assertIsDisplayed()
        says("Friend")
        page.onNodeWithText("Person · Friend").assertDoesNotExist()
    }

    @Test fun `a club of yours is among the top results, and opens`() {
        service.withClubs()
        show()
        type("tide", waitFor = "Club · 4 members")
        button("Tidewater").inView().performClick()
        assertEquals("club tide", opened.last())
        page.everyTargetIsBigEnough()
        box.performTextClearance()
        appears("Recent")
        button("tide").assertIsDisplayed()
    }

    @Test fun `clubs have a list of their own, also by what they say about themselves`() {
        service.withClubs()
        show()
        scope("Clubs")
        type("sea stories", waitFor = "Tidewater")
        heading("Your clubs").assertIsDisplayed()
        says("4 members")
        isGone("Quiet Pages")
        box.performTextInput(" on the moon")
        appears("None of your clubs match. Clubs are private, so search shows only the ones you're in.")
    }

    @Test fun `when your clubs can't be asked it says so instead of that none match`() {
        service.withClubs()
        service.before = { if (it == "myClubs") throw BackendError(null, "offline", "") }
        show()
        scope("Clubs")
        type("tide", waitFor = "You're not connected. Connect to see your clubs.")
        service.before = {}
        button("Try again").inView().performClick()
        appears("Tidewater")
    }

    @Test fun `starting a club can be looked for`() {
        show()
        type("start a club", waitFor = "In Book Worms")
        button("Start a club").inView().performClick()
        assertEquals("StartClub", opened.single().toString())
    }

    @Test fun `nobody by that name leads to your own link`() {
        service.withPeople()
        show()
        scope("People")
        type("xyzzy", waitFor = "Nobody by that name yet. Try their @username, or send them your profile link.")
        button("Invite a friend").inView().performClick()
        val sent = shadowOf(RuntimeEnvironment.getApplication()).nextStartedActivity
        assertTrue("${sent?.extras}", sent != null)
    }

    @Test fun `people who can't be looked for say so, and can be asked again`() {
        service.withPeople()
        service.before = { if (it.startsWith("findPeople")) throw BackendError(null, "offline", "") }
        show()
        scope("People")
        type("priya", waitFor = "Couldn't search for people")
        service.before = {}
        button("Try again").performClick()
        appears("Priya Nair")
    }

    // What's found

    @Test fun `everything that fits in one list, and each says what it is`() {
        show()
        type("saga", waitFor = "Saga (2012)")
        appears("Sagas of Old")
        for (section in listOf("In your library", "Authors", "Books", "Comics")) heading(section).assertDoesNotExist()
        says("Saga of the Volsungs")
        says("Book · Anon · In your library")
        says("Series · Anon · 4 books")
        says("Françoise Sagan")
        says("Author · 1935–2004 · Wrote Bonjour tristesse")
        says("Book · Richard Fidler, Kári Gíslason · 2017")
        says("2 people you know have this")
        says("Some results powered by Google.")
        says("Comic · Image Comics · 2012– · 72 issues")
        page.onNode(hasContentDescription("Top Results")).assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a tap opens what it's on`() {
        show()
        type("saga", waitFor = "Saga (2012)")
        button("Saga of the Volsungs").inView().performClick()
        button("Françoise Sagan").inView().performClick()
        button("Saga (2012)").inView().performClick()
        appears("Sagas of Old")
        button("Sagas of Old").inView().performClick()
        button("Saga Land").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened.size == 5 }
        assertEquals(listOf("book-c1", "Françoise Sagan", saga, volsungs, "cat-Saga Land"), opened.map { (it as? Author)?.name ?: it })
        box.performTextClearance()
        appears("Recent")
        button("saga").performClick()
        appears("Saga Land")
    }

    @Test fun `a book is added from its row, and then may be what you're reading`() {
        show()
        type("saga", waitFor = "Saga Land")
        named("Want to read Saga Land").inView().performClick()
        appears("Added to Want to read")
        assertEquals("want_to_read", service.books.first().status)
        button("Reading it now?").inView().performClick()
        goes("Reading it now?")
        assertEquals("reading", service.books.first().status)
    }

    private fun shown(words: String) = page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().size

    @Test fun `one that's added keeps its place while the slower answers are on their way`() {
        show()
        type("saga", waitFor = "Saga Land")
        assertEquals(1, shown("In your library"))
        val stats = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("stats")) stats.await() }
        named("Want to read Saga Land").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); shelf.books.value?.size == 3 }
        page.waitForIdle()
        assertEquals(1, shown("In your library"))
        says("Added to Want to read")
        stats.complete(Unit)
        page.waitForIdle()
        assertEquals(1, shown("In your library"))
    }

    @Test fun `one added somewhere else is listed once, as yours`() {
        service.before = { if (it.startsWith("shelve")) throw BackendError(503, "down", "") }
        show()
        type("saga", waitFor = "Saga Land")
        named("Want to read Saga Land").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); shown("Couldn't add Saga Land.") > 0 }
        button("OK").performClick()
        service.before = {}
        page.activity.lifecycleScope.launch {
            service.shelve("cat-Saga Land", "want_to_read", null)
            shelf.refresh()
        }
        appears("Book · Richard Fidler, Kári Gíslason · In your library")
        isGone("Book · Richard Fidler, Kári Gíslason · 2017")
        isGone("Added to Want to read")
        scope("Books")
        assertEquals(1, page.onAllNodes(hasText("Saga Land") and hasClickAction()).fetchSemanticsNodes().size)
    }

    @Test fun `one you take out of your library again can be added again`() {
        show()
        type("saga", waitFor = "Saga Land")
        named("Want to read Saga Land").inView().performClick()
        appears("Added to Want to read")
        page.activity.lifecycleScope.launch { actions.remove(shelf.books.value!!.first { it.book.title == "Saga Land" }) }
        goes("Added to Want to read")
        named("Want to read Saga Land").inView().assertIsDisplayed()
    }

    @Test fun `back from a book you're where you were, and other words start at the top`() {
        service.found = { q -> (1..12).map { FoundBook("$q number $it", authors = listOf("Ana Writer"), openLibraryId = "$q$it") } }
        val phone = StateRestorationTester(page)
        show(phone::setContent)
        scope("Books")
        type("saga", waitFor = "saga number 12")
        page.onNodeWithText("saga number 12").performScrollTo()
        fun place() = page.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange)).fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value()
        val before = place()
        assertTrue(before > 0f)
        phone.emulateSavedInstanceStateRestore()
        appears("saga number 12")
        assertEquals(before, place())
        type("s", waitFor = "sagas number 12")
        assertEquals(0f, place())
    }

    @Test fun `a book that couldn't be added says why, and its button stays`() {
        service.before = { if (it.startsWith("shelve")) throw BackendError(503, "down", "") }
        show()
        type("saga", waitFor = "Saga Land")
        named("Want to read Saga Land").inView().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Couldn't add Saga Land.", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        button("OK").performClick()
        named("Want to read Saga Land").inView().assertIsDisplayed()
    }

    @Test @Config(qualifiers = "w700dp-h891dp-xhdpi")
    fun `where there's room the button has its words`() {
        show()
        type("saga", waitFor = "Saga Land")
        assertEquals(2, page.onAllNodes(hasText("Want to read") and hasClickAction()).fetchSemanticsNodes().size)
    }

    @Test fun `one kind is a tap away, with all there is of it`() {
        service.books = List(6) { row("Saga $it", "finished", id = "s$it") }
        show()
        type("saga", waitFor = "Saga 4")
        isGone("Saga 5")
        scope("Books")
        heading("In your library").assertIsDisplayed()
        says("Saga 5")
        heading("Books").inView().assertIsDisplayed()
        isGone("Françoise Sagan")
        scope("Series")
        appears("Anon · 4 books")
        heading("Series").assertIsDisplayed()
        button("Sagas of Old").performClick()
        assertEquals(volsungs, opened.single())
        scope("Authors")
        appears("1935–2004 · Wrote Bonjour tristesse")
    }

    @Test fun `an issue you name comes first among comics`() {
        show()
        scope("Comics")
        type("saga 12", waitFor = "Saga (2012) #12")
        says("Saga (2012) · 2013-04-10")
        says("Comic details from Metron, the open comic database.")
        button("Saga (2012) #12").inView().performClick()
        assertEquals(issue, opened.single())
    }

    @Test fun `nothing matches only once everybody has answered`() {
        show()
        type("zzzz", waitFor = "Nothing matches “zzzz”. Try fewer words, or add a book by hand.")
        button("Can't find it? Add it by hand").inView().performClick()
        appears("Add to my library")
        page.onNode(hasSetTextAction() and hasText("zzzz") and hasText("Title")).assertExists()
    }

    @Test fun `each scope says when it finds nothing`() {
        show()
        box.performTextInput("zz")
        scope("Books")
        appears("No books match. Try fewer words.")
        scope("Authors")
        appears("Type one more letter to look for authors.")
        box.performTextInput("zz")
        appears("No authors match. Try their last name.")
        scope("Series")
        appears("No series match. Try the series' name, or look for one of its books.")
        box.performTextClearance()
        box.performTextInput("zz")
        appears("Type one more letter to look for series.")
        box.performTextInput("zz")
        scope("Comics")
        appears("No series found. Try the series name alone, or look for collected editions under Books.")
    }

    @Test fun `a catalog that doesn't answer is named, and the rest shows`() {
        service.before = { if (it == "searchBooks saga" || it.startsWith("searchComics") || it.startsWith("searchAuthors") || it.startsWith("searchSeries")) throw BackendError(503, "website", "") }
        show()
        type("saga", waitFor = "Couldn't look for authors, series and comics. Pick one above to try again.")
        says("Saga of the Volsungs")
        says("Book search isn't responding. Try again in a moment.")
        scope("Authors")
        appears("Author search isn't responding. Try again in a moment.")
        scope("Series")
        appears("Series search isn't responding. Try again in a moment.")
        scope("Comics")
        appears("Comic search isn't responding.")
        service.before = {}
        scope("Top Results")
        scope("Comics")
        appears("Saga (2012)")
        scope("Top Results")
        says("Saga (2012)")
        page.onNode(hasText("Couldn't look for", substring = true)).assertExists()
    }

    @Test fun `when the catalog doesn't answer, the books known at once stay above that line`() {
        service.foundAtOnce = service.found
        service.before = { if (it == "searchBooks saga") throw BackendError(503, "website", "") }
        show()
        type("saga", waitFor = "Book search isn't responding. Try again in a moment.")
        says("Saga Land")
    }

    @Test fun `the app's own pages are there too`() {
        show()
        type("goodreads", waitFor = "In Book Worms")
        button("Import from Goodreads and more").inView().performClick()
        assertEquals("Import", opened.single().toString())
    }

    // Holding a book

    private fun SemanticsNodeInteraction.hold() = performTouchInput { longClick() }

    @Test fun `holding a book offers where to put it`() {
        show()
        type("saga", waitFor = "Saga Land")
        button("Saga Land").inView().hold()
        appears("Reading now")
        for (choice in listOf("Want to read", "Reading now", "Read", "See the book")) button(choice).assertIsDisplayed()
        page.everyTargetIsBigEnough()
        button("Read").performClick()
        appears("Added to Read")
        assertEquals("finished", service.books.first().status)
        button("Saga Land").inView().hold()
        page.waitForIdle()
        page.onNode(hasText("Reading now")).assertDoesNotExist()
    }

    @Test fun `the menu leads to the book's page, and TalkBack hears of it`() {
        show()
        type("saga", waitFor = "Saga Land")
        val line = button("Saga Land").inView().fetchSemanticsNode().config
        assertEquals("More ways to add", line[SemanticsActions.OnLongClick].label)
        button("Saga Land").hold()
        appears("See the book")
        button("See the book").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened.isNotEmpty() }
        assertEquals("cat-Saga Land", opened.single())
    }

    // The box

    @Test fun `a search is kept when it's meant, and Clear forgets it`() {
        show()
        type("saga", waitFor = "Saga Land")
        box.performImeAction()
        named("Clear the search").performClick()
        appears("Recent")
        button("saga").assertIsDisplayed()
        button("Clear").performClick()
        goes("Recent")
        heading("Add another way").assertIsDisplayed()
    }

    @Test fun `a tap on the tab that's open is ready to type`() {
        show()
        box.assertIsNotFocused()
        toTop.intValue++
        page.waitForIdle()
        box.assertIsFocused()
    }

    @Test fun `asked for from the Library it's ready for any book, with nothing in the box`() {
        show()
        type("saga", waitFor = "Saga Land")
        scope("Authors")
        ready.value = ""
        page.waitUntil(5_000) { page.waitForIdle(); ready.value == null }
        page.waitForIdle()
        button("Top Results").assertIsSelected()
        box.assertIsFocused()
        heading("Add another way").assertIsDisplayed()
        assertEquals(null, ready.value)
    }

    @Test fun `asked for words that none of your books have, it looks everywhere`() {
        show()
        ready.value = "saga"
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Saga Land")).fetchSemanticsNodes().isNotEmpty() }
        box.assert(hasText("saga")).assertIsNotFocused()
    }

    // Counting

    private fun passes(ms: Long) {
        page.mainClock.advanceTimeBy(ms)
        page.waitForIdle()
    }

    @Test fun `a search the catalog has no book for counts once, and never its words`() {
        show()
        type("zzzz", waitFor = "Nothing matches “zzzz”. Try fewer words, or add a book by hand.")
        passes(2_500)
        assertEquals(listOf("Search.noResults · book"), counted.signals)
        scope("Comics")
        passes(4_000)
        assertEquals(listOf("Search.noResults · book", "Search.noResults · comic"), counted.signals)
        scope("Books")
        passes(4_000)
        assertEquals(2, counted.signals.size)
    }

    @Test fun `one that found something doesn't, nor one that failed`() {
        show()
        type("saga", waitFor = "Saga Land")
        passes(4_000)
        service.before = { throw BackendError(503, "", "") }
        box.performTextInput("x")
        appears("Book search isn't responding. Try again in a moment.")
        passes(4_000)
        assertEquals(emptyList<String>(), counted.signals)
    }
}
