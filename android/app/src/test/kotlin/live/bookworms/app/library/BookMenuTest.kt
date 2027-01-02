package live.bookworms.app.library

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isOn
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.espresso.Espresso
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.AuthorAnswer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.anaShows
import live.bookworms.app.friends.withLending
import live.bookworms.app.friends.withPeople
import live.bookworms.app.home.GettingStarted
import live.bookworms.app.search.authors
import live.bookworms.app.search.yours
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.AuthorKey
import live.bookworms.app.shell.BookSeriesKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.PeopleKey
import live.bookworms.app.shell.PersonKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.Tab.Home
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.FoundBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class BookMenuTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true))
    private val copies = copiesHere()
    private val places = Places()

    /** The day the made-up readers live on: on a later one they'd have stopped reading, and Home would be another page. */
    private val now = LocalDateTime.ofInstant(NOON, ZoneId.systemDefault())

    @Composable
    private fun App() = BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places, { now }) {} }

    private fun show() = page.setContent { App() }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun appears(words: String) = there(hasText(words) or hasContentDescription(words))

    /** The menu is a window of its own, the last one. */
    private fun choices() = page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().map { it.config[SemanticsProperties.Text].first().text }
    private fun choose(what: String) = page.onNode(hasText(what) and hasClickAction() and hasAnyAncestor(isPopup())).performClick()
    private fun hold(what: SemanticsMatcher) {
        there(what)
        page.onAllNodes(hasScrollToNodeAction()).onFirst().let { if (page.onAllNodes(what).fetchSemanticsNodes().isEmpty()) it.performScrollToNode(what) }
        page.onNode(what).performTouchInput { longClick() }
        there(hasText("Remove from library"))
    }
    private fun back() = page.runOnUiThread { Espresso.pressBackUnconditionally() }
    private fun cover(title: String) = hasContentDescription(title, substring = true) and hasClickAction() and hasAnyAncestor(isPopup()).not()
    private fun inLibrary(vararg rows: ShelfRow) {
        service.books = rows.toList()
        places.select(Tab.Library)
        show()
    }

    @Test fun `each status has its own choices`() {
        inLibrary(row("Reading", "reading", 20.0), row("Wanted", "want_to_read"), row("Done", "finished", 100.0, finished = "2026-11-02"), row("Left", "did_not_finish", 12.0))
        val log = listOf("Log progress", "Finished it today")
        fun end(lend: Boolean = true) = listOfNotNull("Add to shelf…", "Choose cover art", "Recommend to a friend", "Lend this copy".takeIf { lend }, "Share", "Remove from library")
        for ((title, offers) in listOf(
            "Reading" to log + listOf("Want to read", "Read…", "Didn't finish") + end(),
            "Wanted" to log + listOf("Reading now", "Read…", "Didn't finish") + end(lend = false),
            "Done" to listOf("Change finish date…", "Reading now", "Want to read", "Didn't finish") + end(),
            "Left" to log + listOf("Reading now", "Want to read", "Read…") + end(),
        )) {
            page.waitForIdle()
            there(hasScrollToNodeAction())
            page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("4 books")).fetchSemanticsNodes().isNotEmpty() }
            page.onNode(hasScrollToNodeAction()).performScrollToNode(cover("$title by"))
            hold(cover("$title by"))
            assertEquals(title, offers, choices())
            page.onNode(isHeading() and hasText("Move to")).assertExists()
            page.everyTargetIsBigEnough()
            back()
            gone(isPopup())
        }
    }

    @Test fun `moving it shows at once, with Undo`() {
        inLibrary(row("Dune", "want_to_read"))
        hold(cover("Dune by"))
        choose("Reading now")
        appears("Moved to Reading now")
        assertEquals("reading", service.books.single().status)
        page.onNodeWithText("Undo").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.books.single().status == "want_to_read" }
    }

    // On somebody else's page

    private fun onAnasPage(vararg yours: ShelfRow) {
        service.withPeople().anaShows()
        service.books = yours.toList()
        places.select(Tab.Social)
        places.open(PersonKey("ana_reads"))
        show()
    }
    /** On their shelves, which stand below the rest of the page. */
    private fun theirs(title: String): SemanticsNodeInteraction {
        val it = hasContentDescription("$title by", substring = true) and hasClickAction()
        page.waitUntil(5_000) { page.waitForIdle(); runCatching { page.onNode(hasScrollToNodeAction() and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange)).performScrollToNode(it) }.isSuccess }
        return page.onAllNodes(it).onFirst()
    }
    private fun holdTheirs(title: String) {
        theirs(title).performSemanticsAction(SemanticsActions.OnLongClick)
        there(isPopup())
    }

    @Test fun `a book of theirs comes into your library from there, and then it has your menu`() {
        onAnasPage(row("Emma", "finished", author = "Jane Austen"))
        holdTheirs("Persuasion")
        assertEquals(listOf("Want to read", "Reading now", "Read", "Recommend to a friend", "Share"), choices())
        choose("Want to read")
        appears("Added to Want to read")
        assertEquals("the one on their page, not another of its name", "want_to_read", service.books.single { it.bookId == "book-Persuasion" }.status)
        holdTheirs("Persuasion")
        assertTrue("Remove from library" in choices())
    }

    @Test fun `it can go on a shelf of yours right away`() {
        service.mine = listOf(MyShelf("rainy", "Rainy days", null, emptyList()))
        onAnasPage(row("Emma", "finished", author = "Jane Austen"))
        holdTheirs("Persuasion")
        choose("Add to a shelf…")
        choose("Rainy days")
        page.waitUntil(5_000) { page.waitForIdle(); service.mine.single().books.isNotEmpty() }
        assertEquals(listOf(service.books.single { it.bookId == "book-Persuasion" }.id), service.mine.single().books)
    }

    @Test fun `while your library can't be asked, a book of theirs has no menu`() {
        service.before = { if (it == "library") throw BackendError(null, "offline", "") }
        onAnasPage(row("Persuasion", "finished", author = "Jane Austen"))
        assertFalse("or one you have would pass for new", SemanticsActions.OnLongClick in theirs("Persuasion").fetchSemanticsNode().config)
    }

    /** Leo reads Emma, and Ana The Salt Road. */
    private fun withLeo() {
        service.withPeople()
    }
    private fun holdOne(title: String) {
        val cover = hasContentDescription(title, substring = true) and hasClickAction() and SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick)
        there(cover)
        page.onAllNodes(cover).onFirst().performSemanticsAction(SemanticsActions.OnLongClick)
        there(isPopup())
    }

    @Test fun `so does what a friend reads, in the list of them`() {
        withLeo()
        places.select(Tab.Social)
        places.open(PeopleKey())
        show()
        holdOne("Emma")
        assertEquals(listOf("Want to read", "Reading now", "Read", "Recommend to a friend", "Share"), choices())
        choose("Want to read")
        appears("Added to Want to read")
        holdOne("Emma")
        assertTrue("Remove from library" in choices())
    }

    @Test fun `and in Search`() {
        withLeo()
        places.select(Tab.Search)
        show()
        appears("Your friends are reading")
        holdOne("The Salt Road")
        assertEquals(listOf("Want to read", "Reading now", "Read", "Recommend to a friend", "Share"), choices())
    }

    // Lending your copy

    /** What stands under [choice] in an open menu. */
    private fun under(choice: String) = page.onNode(hasText(choice) and hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNode().config[SemanticsProperties.Text].drop(1).map { it.text }
    private fun lent(id: String) = service.lending.find { it.copyId == id }
    private fun lending(sees: String = "friends") {
        service.withLending()
        service.settings = AccountSettings(shelfVisibility = sees)
        inLibrary(*service.books.toTypedArray())
    }

    @Test fun `one tap lends a copy for four weeks, with Undo`() {
        lending()
        hold(cover("Tide Charts by"))
        assertEquals(emptyList<String>(), under("Lend this copy"))
        choose("Lend this copy")
        appears("Friends can now borrow your paper copy")
        assertEquals(28, lent("tide")!!.remindDays)
        page.onNodeWithText("Undo").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); lent("tide") == null }
    }

    @Test fun `while only you see your library, lending says friends don't yet`() {
        lending(sees = "only_me")
        hold(cover("Tide Charts by"))
        choose("Lend this copy")
        appears("On your lending shelf. Friends will see it once you share your library.")
    }

    @Test fun `a copy that couldn't be lent says so, and isn't`() {
        lending()
        service.before = { if (it.startsWith("setLending")) throw BackendError(500, "XX000", "no") }
        hold(cover("Tide Charts by"))
        choose("Lend this copy")
        there(isDialog())
        gone(hasText("Friends can now borrow your paper copy"))
        assertEquals(null, lent("tide"))
    }

    @Test fun `one on the shelf says how it stands, and opens how it's lent`() {
        lending()
        hold(cover("Lantern Season by"))
        assertEquals(listOf("With Leo"), under("Lend this copy"))
        choose("Lend this copy")
        appears("Leo is 34% in")
        assertTrue(service.asked.none { it.startsWith("setLending") })
    }

    @Test fun `when nobody could say how it stands, it isn't lent by a tap`() {
        service.before = { if (it.startsWith("myLending")) throw BackendError(500, "XX000", "no") }
        lending()
        hold(cover("Tide Charts by"))
        choose("Lend this copy")
        appears("Couldn't load how you lend it.")
        assertTrue(service.asked.none { it.startsWith("setLending") })
    }

    @Test fun `a friend's copy, an ebook and an audiobook can't be lent`() {
        service.withLending().lending = emptyList()
        inLibrary(*service.books.map { when (it.id) { "tide" -> it.copy(format = "ebook"); "comet" -> it.copy(format = "audiobook"); else -> it } }.toTypedArray())
        for (title in listOf("The Clockwork Pear", "Tide Charts", "The Paper Comet")) {
            page.waitForIdle()
            there(hasScrollToNodeAction())
            there(hasText("4 books"))
            page.onNode(hasScrollToNodeAction()).performScrollToNode(cover("$title by"))
            hold(cover("$title by"))
            assertTrue(title, "Lend this copy" !in choices())
            back()
            gone(isPopup())
        }
    }

    @Test fun `making a book private takes it off the lending shelf everywhere`() {
        lending()
        there(cover("The Paper Comet by"))
        page.onNode(cover("The Paper Comet by")).performClick()
        appears("Ana asked")
        page.onNode(isToggleable() and hasText("Private")).performSemanticsAction(SemanticsActions.OnClick)
        gone(hasText("Ana asked"))
        assertEquals(null, lent("comet"))
    }

    @Test fun `its cover can be chosen, and what can't be saved is said`() {
        service.covers = listOf(CoverOption("https://covers.example/2.jpg", "Otava · 2021", "fin"))
        service.before = { if (it.startsWith("chooseCover") && it.endsWith("2.jpg")) throw BackendError(500, "", "") }
        inLibrary(row("Dune", "reading", 80.0).copy(ownCoverUrl = "https://covers.example/1.jpg"))
        hold(cover("Dune by"))
        choose("Choose cover art")
        appears("Otava · 2021 · fin")
        page.onNodeWithContentDescription("Otava · 2021 · fin").performClick()
        appears("Couldn't change the cover.")
        page.onNodeWithText("OK").performClick()
        hold(cover("Dune by"))
        choose("Choose cover art")
        appears("Go back to the standard cover")
        page.onNodeWithText("Go back to the standard cover").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.books.single().ownCoverUrl == null }
        gone(hasText("Upload your own"))
    }

    @Test fun `TalkBack has the hold as an action, and a line of the list a button too`() {
        inLibrary(row("Dune", "want_to_read"))
        there(cover("Dune by"))
        assertEquals("More options", page.onNode(cover("Dune by")).fetchSemanticsNode().config[SemanticsActions.OnLongClick].label)
        page.onNodeWithContentDescription("Filter and view").performClick()
        there(hasText("List"))
        page.onNodeWithText("List").performClick()
        page.onNodeWithContentDescription("Close").performClick()
        there(hasContentDescription("More options for Dune"))
        assertEquals("More options", page.onNode(hasText("Dune") and hasClickAction()).fetchSemanticsNode().config[SemanticsActions.OnLongClick].label)
        page.onNodeWithContentDescription("More options for Dune").performClick()
        there(isPopup())
        assertEquals("Log progress", choices().first())
        page.everyTargetIsBigEnough()
    }

    @Test fun `Finished it today, and what can't be saved is said`() {
        service.before = { if (it.startsWith("saveLog")) throw BackendError(null, "", "") }
        inLibrary(row("Dune", "reading", 80.0))
        hold(cover("Dune by"))
        choose("Finished it today")
        appears("OK")
        page.onNodeWithText("OK").performClick()
        service.before = {}
        hold(cover("Dune by"))
        choose("Finished it today")
        page.waitUntil(5_000) { page.waitForIdle(); service.books.single().status == "finished" }
    }

    @Test fun `the log, and the question when you read it, stay when the phone turns`() {
        service.books = listOf(row("Dune", "reading", 80.0))
        places.select(Tab.Library)
        val turning = StateRestorationTester(page)
        turning.setContent { App() }
        hold(cover("Dune by"))
        choose("Log progress")
        appears("Log progress")
        turning.emulateSavedInstanceStateRestore()
        appears("Log progress")
        page.onNodeWithContentDescription("Cancel").performClick()
        gone(hasContentDescription("Cancel"))
        hold(cover("Dune by"))
        choose("Read…")
        appears("Read it before")
        turning.emulateSavedInstanceStateRestore()
        appears("Read it before")
    }

    @Test fun `Remove asks first, says it did, and closes the book's page`() {
        inLibrary(row("Dune", "want_to_read"), row("Emma", "want_to_read"))
        there(cover("Dune by"))
        page.onNode(cover("Dune by")).performClick()
        there(hasContentDescription("Back"))
        places.select(Tab.Home)
        hold(cover("Dune by"))
        choose("Remove from library")
        appears("Remove “Dune” from your library?")
        page.onNodeWithText("Its progress history, rating and review go too.").assertIsDisplayed()
        page.onNodeWithText("Remove").performClick()
        appears("Removed Dune")
        assertEquals(listOf("Emma"), service.books.map { it.book.title })
        places.select(Tab.Library)
        there(cover("Emma by"))
        gone(hasContentDescription("Back"))
    }

    @Test fun `Share offers the book's address`() {
        inLibrary(row("Dune", "want_to_read"))
        hold(cover("Dune by"))
        choose("Share")
        page.waitForIdle()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        assertEquals("https://bookworms.live/books/book-Dune", sent?.getStringExtra(Intent.EXTRA_TEXT))
    }

    // To a friend

    /** The switch between recommending and leaving a note. */
    private val note = isSelectable() and hasText("Note at a spot")

    @Test fun `it can be recommended to a friend, or a note left where you are in it`() {
        service.withPeople()
        inLibrary(row("Dune", "reading", 41.6), row("Emma", "want_to_read"), row("Circe", "finished", 100.0))
        for ((title, start) in listOf("Dune" to "It starts where you are now (41%).", "Emma" to "Use the percent from your e-reader, or your page divided by the page count.", "Circe" to "It starts where you are now (100%).")) {
            there(hasScrollToNodeAction())
            there(hasText("3 books"))
            page.onNode(hasScrollToNodeAction()).performScrollToNode(cover("$title by"))
            hold(cover("$title by"))
            choose("Recommend to a friend")
            appears("Share with friends")
            there(note)
            page.onNode(note).performClick()
            appears(start)
            page.onNodeWithContentDescription("Cancel").performClick()
            gone(note)
        }
    }

    @Test fun `who you recommend it to gets it`() {
        service.withPeople()
        inLibrary(row("Dune", "reading", 41.6))
        hold(cover("Dune by"))
        choose("Recommend to a friend")
        there(isToggleable() and hasText("Ana Reyes"))
        page.onNode(isToggleable() and hasText("Ana Reyes")).performClick()
        page.onNode(hasText("Recommend") and hasClickAction() and isSelectable().not()).performSemanticsAction(SemanticsActions.OnClick)
        appears("Recommended to 1 friend.")
        assertEquals(listOf("sendFriendNote ana book-Dune Recommend null ''"), service.asked.filter { it.startsWith("sendFriendNote") })
    }

    @Test fun `who's picked and what you wrote stay when the phone turns`() {
        service.withPeople().books = listOf(row("Dune", "reading", 41.6))
        places.select(Tab.Library)
        val turning = StateRestorationTester(page)
        turning.setContent { App() }
        hold(cover("Dune by"))
        choose("Recommend to a friend")
        val ana = isToggleable() and hasText("Ana Reyes")
        there(ana)
        page.onNode(ana).performClick()
        page.onNode(hasSetTextAction() and hasAnyAncestor(isDialog())).performTextInput("Sand!")
        turning.emulateSavedInstanceStateRestore()
        there(ana and isOn())
        there(hasSetTextAction() and hasText("Sand!"))
    }

    @Test fun `without friends it leads to finding some`() {
        inLibrary(row("Dune", "want_to_read"))
        hold(cover("Dune by"))
        choose("Recommend to a friend")
        there(hasText("Find friends") and hasAnyAncestor(isDialog()))
        page.onNode(hasText("Find friends") and hasAnyAncestor(isDialog())).performClick()
        page.waitUntil(5_000) { page.waitForIdle(); places.stack(places.tab).last() == PeopleKey(find = true) }
        gone(hasText("Share with friends"))
    }

    /** One of the catalogs, held in Search. */
    private fun foundHeld() {
        service.withPeople().found = { listOf(FoundBook("Saga Land", authors = listOf("Sam Roe"), openLibraryId = "OL1W")) }
        places.select(Tab.Search)
        show()
        there(hasSetTextAction())
        page.onNode(hasSetTextAction()).performTextInput("saga")
        there(hasText("Saga Land"))
        page.onNode(hasText("Saga Land") and hasClickAction()).performScrollTo().performTouchInput { longClick() }
        there(hasText("See the book"))
    }

    @Test fun `so can one you don't have, and it stays out of your library`() {
        foundHeld()
        assertEquals(listOf("Want to read", "Reading now", "Read", "Recommend to a friend", "See the book", "Share"), choices())
        choose("Recommend to a friend")
        there(isToggleable() and hasText("Leo Park"))
        appears("Saga Land")
        page.onNode(isToggleable() and hasText("Leo Park")).performClick()
        page.onNode(hasText("Recommend") and hasClickAction() and isSelectable().not()).performSemanticsAction(SemanticsActions.OnClick)
        appears("Recommended to 1 friend.")
        assertEquals(listOf("sendFriendNote leo cat-Saga Land Recommend null ''"), service.asked.filter { it.startsWith("sendFriendNote") })
        assertEquals(emptyList<ShelfRow>(), service.books)
    }

    @Test fun `one that can't be put in the catalog isn't recommended, and it's said`() {
        service.before = { if (it.startsWith("addToCatalog")) throw BackendError(null, "offline", "") }
        foundHeld()
        choose("Recommend to a friend")
        appears("Couldn't recommend Saga Land.")
        assertTrue(page.onAllNodesWithText("Share with friends").fetchSemanticsNodes().isEmpty())
    }

    // Everywhere

    @Test fun `on Home the book you're in, the others and what's next all have it`() {
        service.books = listOf(row("Dune", "reading", 80.0, updated = "2026-12-05T10:00:00Z"), row("Emma", "reading", 10.0, updated = "2026-12-04T10:00:00Z"), row("Circe", "want_to_read"))
        // With a friend, and the first steps put away, nothing stands between them. Leo would be reading Emma too.
        service.withPeople()
        service.readers = emptyList()
        val notes = Notes()
        GettingStarted(service, FriendStore(service, copies, ME, notes) { NOON }, ClubStore(service, copies, ME, notes) { NOON }, copies, ME, notes).hide()
        show()
        for (title in listOf("Dune", "Emma", "Circe")) {
            val what = (hasText(title) or hasContentDescription(title, substring = true)) and SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick)
            there(what)
            // Scrolled to, the last one is under the tab bar, where a finger doesn't reach it.
            page.onNode(what).performSemanticsAction(SemanticsActions.OnLongClick)
            there(hasText("Remove from library"))
            back()
            gone(isPopup())
        }
        page.onNodeWithContentDescription("More options for Emma").assertExists()
    }

    @Test fun `in Search yours have it, and one that isn't can be shared`() {
        service.books = listOf(row("Saga One", "reading"))
        service.found = { listOf(FoundBook("Saga Land", authors = listOf("Sam Roe"), openLibraryId = "OL1W")) }
        places.select(Tab.Search)
        show()
        there(hasSetTextAction())
        page.onNode(hasSetTextAction()).performTextInput("saga")
        there(hasText("Saga Land"))
        hold(hasText("Saga One") and hasClickAction())
        assertTrue("Didn't finish" in choices())
        back()
        gone(isPopup())
        page.onNode(hasText("Saga Land") and hasClickAction()).performScrollTo().performTouchInput { longClick() }
        there(hasText("See the book"))
        choose("Share")
        page.waitUntil(5_000) { page.waitForIdle(); shadowOf(page.activity).peekNextStartedActivity() != null }
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        assertEquals("https://bookworms.live/books/cat-Saga%20Land", sent?.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `on an author's page and a series' too`() {
        val dune = row("Dune", "finished", 100.0)
        service.books = listOf(dune.copy(book = dune.book.copy(seriesName = "Dune Saga", seriesPosition = 1.0, series = JsonPrimitive("5"))), row("Emma", "want_to_read"))
        service.author = AuthorAnswer(books = listOf(FoundBook("Hellstrom", authors = listOf("Ana Writer"), openLibraryId = "OL2W")))
        places.open(AuthorKey("Ana Writer"))
        show()
        hold(cover("Emma"))
        back()
        gone(isPopup())
        there(cover("Hellstrom") and SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick))
        page.onNode(cover("Hellstrom") and SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick)).performScrollTo().performTouchInput { longClick() }
        there(hasText("See the book"))
        choose("Reading now")
        page.waitUntil(5_000) { page.waitForIdle(); service.books.any { it.status == "reading" } }
        page.runOnIdle { places.open(BookSeriesKey("Dune Saga", "Ana Writer")) }
        val line = hasText("Dune", substring = true) and SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick)
        hold(line)
        assertTrue("Change finish date…" in choices())
    }
}
