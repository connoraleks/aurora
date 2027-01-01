package live.bookworms.app.discover

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import kotlinx.coroutines.flow.map
import live.bookworms.app.clubs.OpenVotes
import live.bookworms.app.clubs.withVote
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MoreLike
import live.bookworms.app.data.Taste
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.pick.PickVoteModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class DiscoverPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun pick(name: String, reason: String = "", shelf: String? = null, pages: Int = 320, genres: List<String> = listOf("horror")) = Suggestion(
        name, null, FoundBook(name, authors = listOf("Ana Writer"), openLibraryId = name, pageCount = pages), reason, genres = genres, onShelf = shelf == "want_to_read", shelf = shelf,
    )

    private val service = FakeBackend().apply {
        rows = listOf(
            SuggestionRow("picked", "Picked for you", "Chosen this week", listOf(pick("Lantern", "You finished every lighthouse book you began."), pick("Harbor", "Short, and set at sea."))),
            SuggestionRow("loved", "Because you loved Emma", items = (1..12).map { pick("Novel $it", "Reason $it") }),
            SuggestionRow("friends", "Friends loved", items = listOf(pick("Salt", "Sam gave it five stars", pages = 180, genres = emptyList()).copy(social = "Sam and Ben want it"))),
        )
    }
    private val opened = mutableListOf<String>()
    private val alike = mutableListOf<MoreLike>()
    private var finds = 0
    private var awards = 0
    private val notes = Notes()
    private val doors = SuggestionDoors(opened::add, alike::add, find = { finds++ }) { awards++ }
    private val parts by lazy {
        val copies = copiesHere()
        val shelf = ShelfModel(service, copies, ME)
        val adding = Adding(service, shelf, BookActions(service, shelf, notes))
        SuggestionParts(shelf, adding, Dismissals(service, notes), Tastes(service, notes), SeenSuggestions(copies, ME), notes, OpenVotes(service, adding, ME, notes))
    }

    private fun put(content: @Composable () -> Unit) {
        page.setContent { BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { content() } } }
        page.waitForIdle()
    }
    private fun show(genre: String? = null) = DiscoverModel(service, parts, genre).let { model -> put { DiscoverPage(model, doors, {}) } }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun card(title: String) = page.onNode(hasClickAction() and hasContentDescription("$title by Ana Writer", substring = true))
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun there(words: String) = page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); there(words) }
    private fun goes(words: String) = page.waitUntil(5_000) { page.waitForIdle(); !there(words) }
    /** Down to a row, and until what's asked for is well inside the page. */
    private fun scrollTo(words: String) {
        val list = page.onNode(hasScrollToNodeAction() and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange))
        list.performScrollToNode(hasText(words) or hasContentDescription(words))
        val top = page.onAllNodes(hasText(words) or hasContentDescription(words))[0].fetchSemanticsNode().positionInRoot.y
        list.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, top - 300f) }
        page.waitForIdle()
    }
    private fun asked(what: String) = page.waitUntil(5_000) { page.waitForIdle(); what in service.asked }

    @Test fun `the picks stand large, and the rest in rows that say why`() {
        show()
        appears("Picked for you")
        heading("Picked for you").assertIsDisplayed()
        page.onNodeWithText("1 OF 2").assertIsDisplayed()
        page.onNodeWithText("You finished every lighthouse book you began.").assertIsDisplayed()
        page.onNodeWithText("Chosen this week").assertExists()
        scrollTo("Friends loved")
        named("Salt by Ana Writer. Sam gave it five stars. Sam and Ben want it. 180 pages").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened.isNotEmpty() }
        assertEquals(listOf("cat-Salt"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a long row shows eight, and all of them when asked`() {
        show()
        appears("Because you loved Emma")
        card("Novel 8").assertExists()
        card("Novel 9").assertDoesNotExist()
        scrollTo("See all 12")
        button("See all 12").performClick()
        card("Novel 9").assertExists()
        card("Novel 12").assertExists()
        button("Show less").performClick()
        card("Novel 9").assertDoesNotExist()
    }

    @Test fun `Want to read marks it, and the next tap begins it`() {
        service.rows = service.rows + SuggestionRow("more", "More", items = listOf(pick("Dune", shelf = "want_to_read")))
        service.books = listOf(row("Dune", "want_to_read", id = "Dune"))
        service.rows = service.rows.map { row -> row.copy(items = row.items.map { if (it.key == "Dune") it.copy(bookId = "book-Dune") else it }) }
        show()
        appears("Want to read Novel 1")
        scrollTo("Want to read Novel 1")
        named("Want to read Novel 1").performClick()
        goes("Want to read Novel 1")
        named("Novel 1 by Ana Writer. On your list. Reason 1. 320 pages").assertExists()
        scrollTo("More")
        named("Start reading Dune").performScrollTo().performClick()
        goes("Start reading Dune")
        assertEquals("It was in Want to read. Moved it to Reading now.", notes.now.value?.text)
    }

    @Test fun `the big card's own button`() {
        show()
        appears("Picked for you")
        page.onAllNodes(hasClickAction() and hasText("Want to read"))[0].performClick()
        asked("shelve cat-Lantern want_to_read 320")
        appears("On your list")
    }

    @Test fun `the menu has the rest, also by holding the cover`() {
        show()
        appears("Picked for you")
        scrollTo("More options for Salt")
        named("More options for Salt").performClick()
        for (choice in listOf("I've read it", "More like this", "Not interested", "Not Ana Writer", "Not now")) button(choice).assertExists()
        heading("Not for me").assertExists()
        button("Not my kind of book").assertDoesNotExist()
        button("More like this").performClick()
        assertEquals(listOf("Salt"), alike.map { it.title })
        scrollTo("Because you loved Emma")
        card("Novel 1").performScrollTo().performTouchInput { longClick() }
        button("Not my kind of book").assertExists()
        button("Too long (under 320 pages)").performClick()
        goes("More options for Novel 1")
        assertEquals("Under 320 pages from now on.", notes.now.value?.text)
        assertEquals(emptyList<String>(), opened)
    }

    @Test fun `a club that takes nominations can have it`() {
        service.withVote(VoteStatus.Nominating)
        show()
        appears("Picked for you")
        page.waitUntil(5_000) { page.waitForIdle(); "openRounds" in service.asked }
        scrollTo("More options for Salt")
        named("More options for Salt").performClick()
        button("Suggest to Tidewater").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); notes.now.value != null }
        assertEquals("Suggested Salt to Tidewater.", notes.now.value?.text)
        assertTrue("nominate r-feb cat-Salt Found in Discover" in service.asked)
        // It's there now.
        scrollTo("More options for Salt")
        named("More options for Salt").performClick()
        button("Suggest to Tidewater").performClick()
        appears("That book is already nominated.")
        button("OK").performClick()
        // Voting opened while you looked around.
        service.withVote(VoteStatus.Voting)
        scrollTo("More options for Novel 1")
        named("More options for Novel 1").performScrollTo().performClick()
        button("Suggest to Tidewater").performClick()
        appears("Nominations are closed for this round.")
        button("OK").performClick()
        named("More options for Novel 1").performScrollTo().performClick()
        button("More like this").assertExists()
        button("Suggest to Tidewater").assertDoesNotExist()
    }

    @Test fun `one you've read gets its stars, or none`() {
        show()
        appears("Picked for you")
        scrollTo("Because you loved Emma")
        named("More options for Novel 1").performScrollTo().performClick()
        button("I've read it").performClick()
        heading("How was Novel 1?").assertIsDisplayed()
        button("Save").assertIsNotEnabled()
        button("Skip").performClick()
        goes("How was Novel 1?")
        assertTrue("finishEarlier copy-cat-Novel 1 null" in service.asked)
        assertEquals("Added Novel 1 to your read books.", notes.now.value?.text)
        goes("More options for Novel 1")
    }

    @Test fun `a genre and a length narrow it, and each has its way off`() {
        show()
        appears("Picked for you")
        button("Filter").performClick()
        button("Mystery").performScrollTo().performClick()
        asked("discover mystery")
        page.onNode(isSelected() and hasText("Mystery")).assertExists()
        service.rows = emptyList()
        button("Short").performScrollTo().performClick()
        asked("discover mystery short")
        named("Close").performClick()
        goes("Close")
        appears("Nothing matches yet")
        named("Filter, 2 on").assertIsDisplayed()
        button("Find a book").performScrollTo().performClick()
        assertEquals(1, finds)
        named("Remove filter: Short").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.count { it == "discover mystery" } == 2 }
        appears("Clear filters")
        button("Clear filters").performScrollTo().performClick()
        appears("No suggestions yet")
        button("Filter").assertIsDisplayed()
    }

    @Test fun `it can open on a genre`() {
        show("horror")
        asked("discover horror")
        appears("Discover")
        named("Remove filter: Horror").assertIsDisplayed()
    }

    @Test fun `what couldn't be loaded is asked for again`() {
        service.before = { if (it == "discover") throw BackendError(500, "", "") }
        show()
        appears("Couldn't load suggestions")
        service.before = {}
        button("Try again").performClick()
        appears("Picked for you")
    }

    @Test fun `the awards have a page of their own`() {
        service.rows = service.rows + SuggestionRow("awards", "Award winners", items = (1..9).map { pick("Winner $it").copy(whole = true) })
        show()
        appears("Picked for you")
        button("Awards").performClick()
        scrollTo("All awards")
        button("All awards").performClick()
        assertEquals(2, awards)
        card("Winner 9").assertExists()
    }

    @Test fun `friends can be asked, but not while you narrow it down`() {
        var asks = 0
        val model = DiscoverModel(service, parts)
        service.before = { if (it == "pickVote") throw BackendError(500, "", "") }
        val votes = PickVoteModel(service, notes)
        put { DiscoverPage(model, doors, null, votes = votes) { asks++ } }
        appears("Picked for you")
        button("Ask friends").assertDoesNotExist()
        service.before = {}
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED).moveToState(Lifecycle.State.RESUMED)
        appears("Ask friends")
        button("Ask friends").performClick()
        assertEquals(1, asks)
        page.runOnUiThread { model.narrow("horror", null) }
        goes("Ask friends")
    }

    @Test fun `where they come from`() {
        show()
        appears("Picked for you")
        named("Where suggestions come from").performClick()
        page.onNodeWithText("Ratings and popular books come from Open Library.").assertIsDisplayed()
        button("OK").performClick()
        goes("Ratings and popular books come from Open Library.")
    }

    @Test fun `your picks are tuned`() {
        service.taste = Taste(genres = listOf("horror"), avoid = listOf("poetry"), maxPages = 500, loved = listOf(FoundBook("Emma", authors = listOf("Jane Austen"))))
        service.found = { listOf(FoundBook("Dune", authors = listOf("Frank Herbert"), openLibraryId = "d")) }
        show()
        appears("Picked for you")
        button("Tune your picks").performClick()
        appears("Genres you love")
        val horror = page.onAllNodes(hasClickAction() and hasText("Horror"))
        horror[0].assertIsSelected()
        horror[1].performScrollTo().performClick().assertIsSelected()
        horror[0].assertIsNotSelected()
        named("How long?: Up to 500 pages").performScrollTo().performClick()
        button("Up to 300 pages").performClick()
        named("Remove Emma").performScrollTo().performClick()
        page.onNode(hasSetTextAction()).performScrollTo().performTextInput("dune")
        appears("Dune")
        button("Dune").performScrollTo().performClick()
        named("Remove Dune").assertExists()
        named("Cancel").performClick()
        button("Keep writing").performClick()
        button("Save").performClick()
        goes("Genres you love")
        assertEquals(Taste(avoid = listOf("poetry", "horror"), maxPages = 300, loved = listOf(FoundBook("Dune", authors = listOf("Frank Herbert"), openLibraryId = "d"))), service.taste)
        assertEquals(2, service.asked.count { it == "discover" })
    }

    @Test fun `answers changed elsewhere are the ones you go on from`() {
        service.taste = Taste(genres = listOf("horror"))
        show()
        appears("Picked for you")
        service.taste = Taste(genres = listOf("poetry"))
        button("Tune your picks").performClick()
        appears("Genres you love")
        page.onAllNodes(hasClickAction() and hasText("Horror"))[0].assertIsNotSelected().performScrollTo().performClick()
        button("Save").performClick()
        goes("Genres you love")
        assertEquals(listOf("poetry", "horror"), service.taste.genres)
    }

    @Test fun `answers that didn't come are asked for before they're changed`() {
        service.before = { if (it == "taste") throw BackendError(500, "", "") }
        show()
        appears("Picked for you")
        button("Tune your picks").performClick()
        appears("Couldn't load your answers. Check your connection and try again.")
        button("Save").assertDoesNotExist()
        service.before = {}
        button("Try again").performClick()
        appears("Genres you love")
    }

    @Test fun `more like a book`() {
        service.alike = listOf(SuggestionRow("subjects", "More space opera", items = listOf(pick("Foundation"))), SuggestionRow("author", "More by Frank Herbert", items = listOf(pick("The Green Brain"))))
        val model = MoreLikeModel(service, parts, MoreLike("Dune", listOf("Frank Herbert")))
        put { MoreLikePage(model, doors) {} }
        appears("More space opera")
        heading("More like Dune").assertIsDisplayed()
        page.onNodeWithText("Books about the same things, then more by the same author.").assertIsDisplayed()
        heading("More by Frank Herbert").assertExists()
    }

    @Test fun `nothing like it`() {
        val model = MoreLikeModel(service, parts, MoreLike("Dune", listOf("Frank Herbert")))
        put { MoreLikePage(model, doors) {} }
        appears("Nothing similar found")
    }

    @Test fun `at the foot of a book's page the first row has a plain name`() {
        service.alike = listOf(SuggestionRow("subjects", "More space opera", items = listOf(pick("Foundation"))), SuggestionRow("author", "More by Frank Herbert", items = listOf(pick("The Green Brain"))))
        val model = MoreLikeModel(service, parts, MoreLike("Dune", listOf("Frank Herbert")))
        put { MoreLikeThis(model, doors) }
        appears("More like this")
        heading("More by Frank Herbert").assertExists()
        heading("More space opera").assertDoesNotExist()
    }

    @Test @Config(qualifiers = "w411dp-h891dp-xhdpi", fontScale = 2f) fun `with the largest text everything is still there`() {
        show()
        appears("Picked for you")
        page.everyTargetIsBigEnough()
        scrollTo("Want to read Novel 1")
        named("Want to read Novel 1").assertIsDisplayed()
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w841dp-h701dp-land-xhdpi") fun `on a wide screen the picks stand beside the rows`() {
        show()
        appears("Picked for you")
        val picks = heading("Picked for you").getUnclippedBoundsInRoot()
        val loved = heading("Because you loved Emma").getUnclippedBoundsInRoot()
        assertEquals(picks.top.value, loved.top.value, 2f)
        assertTrue(loved.left > picks.right)
        page.everyTargetIsBigEnough()
    }
}
