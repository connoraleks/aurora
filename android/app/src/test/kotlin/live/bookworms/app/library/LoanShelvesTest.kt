package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.lifecycle.viewModelScope
import androidx.test.espresso.Espresso
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.KnownLoans
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withLending
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.BorrowKey
import live.bookworms.app.shell.LendingKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Keepsake
import live.bookworms.rules.LoanKind
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The Library's own two shelves, which fill themselves: what you lend, and what you have from friends. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class LoanShelvesTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withLending().apply { mine = listOf(MyShelf("s1", "Cozy", "For rainy days", listOf("tide"))) }
    private val copies = copiesHere()
    private val places = Places().apply { select(Tab.Library) }

    /** What the app knows lives as long as this. */
    private var account by mutableStateOf(Account(ME, "sam@example.com"))

    @Composable
    private fun App() = BookWormsTheme { MainScreen(service, copies, account, places, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    private fun start() {
        page.setContent { App() }
        there(shelf("All books, 4 books"))
    }

    private fun has(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); has(what) }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); !has(what) }
    private fun press(what: SemanticsMatcher) {
        there(what and hasClickAction())
        page.onNode(what and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun named(name: String) = hasContentDescription(name) or hasText(name)
    private fun back() = page.runOnUiThread { Espresso.pressBackUnconditionally() }

    private fun shelf(says: String) = hasContentDescription("Shelf") and hasStateDescription(says)
    private fun menu() = page.onNode(hasContentDescription("Shelf")).performClick()
    private fun choice(what: String) = hasText(what) and hasClickAction() and hasAnyAncestor(isPopup())
    private fun open(name: String, says: String) {
        menu()
        there(choice(name))
        press(choice(name))
        there(shelf(says))
    }
    private fun lending() {
        start()
        open("Lending (2)", "Lending, 2 books")
    }
    private fun book(says: String) = hasContentDescription(says) and hasClickAction()
    private fun heading(title: String, count: String) = isHeading() and hasText(title) and hasText(count)

    @Test fun `what you lend is a shelf of its own, by who has it and what's home`() {
        lending()
        there(heading("With friends", "1 book"))
        there(heading("At home", "1 book"))
        there(book("Lantern Season by Odile Marsh, With Leo, 34%"))
        there(book("The Paper Comet by Bea Strand, 1 waiting"))
        assertFalse(has(hasContentDescription("Tide Charts", substring = true)))
        // It fills itself.
        assertFalse(has(named("Add books")))
        there(named("Add a book"))
        there(hasContentDescription("Filter and view") and hasStateDescription("Covers"))
        page.everyTargetIsBigEnough()
    }

    @Test fun `both stand in the menu under your own shelves`() {
        start()
        menu()
        there(choice("Borrowed (1)"))
        there(isHeading() and hasText("With friends") and hasAnyAncestor(isPopup()))
        for (what in listOf("All books (4)", "Cozy (1)", "Lending (2)")) assertTrue(what, has(choice(what)))
        press(choice("Lending (2)"))
        there(shelf("Lending, 2 books"))
        menu()
        there(choice("New shelf"))
        for (what in listOf("Share this shelf", "Rename this shelf", "Delete this shelf")) assertFalse(what, has(choice(what)))
    }

    @Test fun `without anything lent there is no such shelf`() {
        service.lending = emptyList()
        service.borrowing = emptyList()
        start()
        menu()
        there(choice("Cozy (1)"))
        for (what in listOf("With friends", "Lending (0)", "Borrowed (0)")) assertFalse(what, has(hasText(what)))
    }

    @Test fun `a friend's book opens your own copy of it`() {
        start()
        open("Borrowed (1)", "Borrowed, 1 book")
        there(heading("From friends", "1 book"))
        press(book("The Clockwork Pear by Piet Arden, By Jan 2"))
        page.waitUntil(5_000) { page.waitForIdle(); places.stack(Tab.Library).last() == BookKey("book-pear") }
    }

    @Test fun `going on to one of your own shelves, and back to every book`() {
        lending()
        open("Cozy (1)", "Cozy, 1 book")
        there(hasText("For rainy days"))
        open("Lending (2)", "Lending, 2 books")
        assertFalse(has(hasText("For rainy days")))
        back()
        there(shelf("All books, 4 books"))
        assertEquals(Tab.Library, places.tab)
    }

    @Test fun `it can be searched and narrowed`() {
        lending()
        press(named("Search your library"))
        there(hasText("Search Lending by title, author or series"))
        page.onNode(hasSetTextAction()).performTextInput("comet")
        there(hasText("“comet”: 1 of 2 books"))
        assertFalse(has(isHeading() and hasText("With friends")))
        press(named("Clear"))
        there(shelf("Lending, 2 books"))
        press(named("Filter and view"))
        press(named("Want to read"))
        press(named("Close"))
        there(hasText("Want to read: 0 of 2 books"))
        there(hasText("Nothing on this shelf matches."))
    }

    @Test fun `as a list and as spines each still says who has it, and it has one order`() {
        lending()
        press(named("Filter and view"))
        for (what in listOf("Group by", "Sort by", "Stack series")) assertFalse(what, has(hasText(what)))
        press(hasText("List"))
        press(named("Close"))
        there(hasText("Lantern Season") and hasText("With Leo, 34%") and hasClickAction())
        there(hasText("The Paper Comet") and hasText("1 waiting") and hasClickAction())
        press(named("Filter and view"))
        press(hasText("Spines"))
        press(named("Close"))
        there(book("Lantern Season by Odile Marsh, With Leo, 34%"))
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f) @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `who has it is never cut off under a thin board, however large the words`() {
        service.built = ShelfLook(ShelfStyle.Oak, edge = ShelfEdge.Names)
        lending()
        val laid = mutableListOf<TextLayoutResult>()
        page.onNode(hasText("With Leo, 34%"), useUnmergedTree = true).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(laid) }
        assertFalse(laid.single().run { isLineEllipsized(lineCount - 1) || didOverflowHeight })
    }

    @Test fun `when its last book leaves it, every book shows again`() {
        service.lending = service.lending.filter { it.copyId == "comet" }.map { it.copy(waiting = emptyList()) }
        start()
        open("Lending (1)", "Lending, 1 book")
        page.onNode(book("The Paper Comet by Bea Strand, At home")).performSemanticsAction(SemanticsActions.OnLongClick)
        press(choice("Lend this copy"))
        press(isToggleable() and hasText("Friends can borrow it"))
        press(named("Cancel"))
        there(shelf("All books, 4 books"))
        // One lent later doesn't bring you back there.
        menu()
        there(choice("Borrowed (1)"))
        assertFalse(has(hasText("Lending (1)")))
    }

    @Test fun `it stays open when the phone turns, and comes back after Android closed the app`() {
        val again = StateRestorationTester(page)
        again.setContent { App() }
        there(shelf("All books, 4 books"))
        open("Lending (2)", "Lending, 2 books")
        service.before = { if (it.startsWith("my")) throw BackendError(500, "XX000", "no") }
        again.emulateSavedInstanceStateRestore()
        there(shelf("Lending, 2 books"))
        service.before = {}
        account = Account(ME, "sam@example.com")
        again.emulateSavedInstanceStateRestore()
        there(shelf("Lending, 2 books"))
    }

    @Test fun `its books can't be put in an order, and your keepsakes stay with your whole library`() {
        lending()
        page.onNode(book("The Paper Comet by Bea Strand, 1 waiting")).performSemanticsAction(SemanticsActions.OnLongClick)
        there(choice("Lend this copy"))
        assertFalse(has(choice("Move in My order…")))
        val two = service.lending.map { it.copy(loan = null) }
        val open = Layouter().view(Asked(service.books, loans = KnownLoans(two, emptyList()), loan = LoanKind.Lending), service.books, "2026-12-31")
        assertEquals(listOf(2), open.sections.map { it.books.size })
        assertFalse(open.sections.any(open::arranges))
        assertTrue(open.withKeepsakes(ShelfLook(keepsakes = listOf(Keepsake.Plant))).sections.all { it.gaps.isEmpty() })
    }

    @Test fun `friends' lending shelf leads to yours, and a friend's book that's with you to its page`() {
        start()
        page.runOnIdle {
            places.select(Tab.Social)
            places.open(LendingKey)
        }
        press(hasText("2 books of yours on your own lending shelf"))
        there(shelf("Lending, 2 books"))
        assertEquals(Tab.Library, places.tab)
        page.runOnIdle { places.select(Tab.Social) }
        press(hasContentDescription("The Clockwork Pear, Leo's copy", substring = true))
        page.waitUntil(5_000) { places.stack(Tab.Social).last() == BookKey("book-pear") }
        back()
        press(hasContentDescription("The Glass Orchard, Ana's copy", substring = true))
        page.waitUntil(5_000) { places.stack(Tab.Social).last() == BorrowKey("ana-orchard") }
        press(hasText("Ask to borrow"))
        page.waitUntil(5_000) { service.asked.any { it.startsWith("askToBorrow ana-orchard") } }
    }

    @Test fun `a door to it clears what's in the way, and it waits until it's known what's on it`() {
        val shelf = ShelfModel(service, copies, ME)
        val loans = MutableStateFlow(KnownLoans())
        val library = LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME, loans = loans) { "2026-12-31" }
        fun until(what: (LibraryView) -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); library.view.value?.let(what) == true }
        page.runOnUiThread { shelf.viewModelScope.launch { shelf.load() } }
        until { it.books == 4 }
        library.search("emma")
        library.status("want_to_read")
        until { it.narrowed }
        library.openLending()
        until { !it.narrowed && it.whole }
        loans.value = KnownLoans(borrowing = emptyList())
        until { it.whole }
        loans.value = KnownLoans(service.lending, emptyList())
        until { it.loan == LoanKind.Lending && it.total == 2 }
        library.search("lantern")
        until { it.shown == 1 && it.total == 2 }
        library.openLoans(LoanKind.Borrowed)
        until { it.whole }
        loans.value = KnownLoans(service.lending, service.borrowing)
        page.waitForIdle()
        until { it.loans.size == 2 && it.whole }
    }
}
