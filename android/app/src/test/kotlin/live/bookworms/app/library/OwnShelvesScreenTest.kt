package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.center
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isNotSelected
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.times
import androidx.test.espresso.Espresso
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.ShelfOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The shelves you make yourself, in the Library: opening one, making, naming, ordering and deleting them. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class OwnShelvesScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Dune", "reading", 20.0), row("Emma", "want_to_read"), row("Circe", "want_to_read"), row("Maus", "finished", 100.0, rating = 8))
        mine = listOf(MyShelf("s1", "Cozy", "For rainy days", listOf("Emma", "Circe")), MyShelf("s2", "Loaned", null, listOf("Dune")), MyShelf("s3", "Someday"))
    }
    private val copies = copiesHere()
    private val places = Places().apply { select(Tab.Library) }

    @Composable
    private fun App() = BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} }

    private fun start() {
        page.setContent { App() }
        there(shelf("All books, 4 books"))
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun told(what: String) = page.waitUntil(5_000) { page.waitForIdle(); service.asked.contains(what) }
    private fun named(name: String) = page.onNode(hasClickAction() and (hasContentDescription(name) or hasText(name)))
    private fun back() = page.runOnUiThread { Espresso.pressBackUnconditionally() }

    /** The pill with the open shelf's name. */
    private fun shelf(says: String) = hasContentDescription("Shelf") and hasStateDescription(says)
    private fun menu() = page.onNode(hasContentDescription("Shelf")).performClick()
    private fun choice(what: String) = hasText(what) and hasClickAction() and hasAnyAncestor(isPopup())
    private fun choose(what: String) {
        // Your shelves come after the books do.
        there(choice(what))
        page.onNode(choice(what)).performScrollTo().performClick()
    }
    private fun open(name: String, says: String) {
        menu()
        choose(name)
        there(shelf(says))
    }

    private val field = hasSetTextAction()
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()

    @Test fun `the name leads to your shelves, and one of them shows its books alone`() {
        start()
        menu()
        there(choice("Cozy (2)"))
        for ((name, on) in listOf("All books (4)" to true, "Cozy (2)" to false, "Loaned (1)" to false, "Someday (0)" to false)) page.onNode(choice(name)).assert(if (on) isSelected() else isNotSelected())
        for (what in listOf("New shelf", "Reorder shelves")) page.onNode(choice(what)).assertExists()
        for (what in listOf("Share this shelf", "Rename this shelf", "Delete this shelf")) page.onNode(choice(what)).assertDoesNotExist()
        page.everyTargetIsBigEnough()
        choose("Cozy (2)")
        there(shelf("Cozy, 2 books"))
        page.onNodeWithText("For rainy days").assertIsDisplayed()
        page.onNode(book("Emma")).assertIsDisplayed()
        page.onNode(book("Circe")).assertIsDisplayed()
        page.onNode(book("Dune")).assertDoesNotExist()
        page.onNode(isHeading() and hasText("Cozy")).assertDoesNotExist()
        menu()
        page.onNode(choice("Cozy (2)")).assert(isSelected())
        choose("All books (4)")
        there(shelf("All books, 4 books"))
        there(isHeading() and hasText("Reading now"))
    }

    @Test fun `Back goes from a shelf to all your books, and a search in it closes first`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        named("Search your library").performClick()
        there(field)
        page.onNode(hasText("Search Cozy by title, author or series")).assertExists()
        page.onNode(field).performTextInput("dune")
        there(hasText("Nothing on this shelf matches."))
        page.onNodeWithText("“dune”: 0 of 2 books").assertIsDisplayed()
        back()
        there(shelf("Cozy, 2 books"))
        back()
        there(shelf("All books, 4 books"))
        assertEquals(Tab.Library, places.tab)
    }

    @Test fun `an empty shelf says so`() {
        start()
        open("Someday (0)", "Someday, 0 books")
        page.onNodeWithText("No books on this shelf yet.").assertIsDisplayed()
        page.onNodeWithText("Clear").assertDoesNotExist()
    }

    @Test fun `a shelf has its own order, with a way back to yours`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        page.onNodeWithContentDescription("Filter and view").assert(hasStateDescription("Covers, my order")).performClick()
        page.onNodeWithText("Group by").assertDoesNotExist()
        for (order in ShelfOrder.entries) page.onNode(hasText(order.label) and hasClickAction()).assertExists()
        page.onNode(hasText("Title") and hasClickAction()).performScrollTo().performClick()
        named("Close").performClick()
        gone(hasText("Sort by"))
        there(hasText("Sorted by title"))
        assertTrue(page.onNode(book("Circe")).getUnclippedBoundsInRoot().left < page.onNode(book("Emma")).getUnclippedBoundsInRoot().left)
        named("Use My order").performClick()
        gone(hasText("Sorted by title"))
        assertTrue(page.onNode(book("Emma")).getUnclippedBoundsInRoot().left < page.onNode(book("Circe")).getUnclippedBoundsInRoot().left)
    }

    @Test fun `your books by your shelves`() {
        start()
        named("Filter and view").performClick()
        page.onNode(hasText("My shelves") and hasClickAction()).performScrollTo().performClick()
        named("Close").performClick()
        there(isHeading() and hasText("Cozy") and hasText("2 books"))
    }

    @Test fun `a new shelf opens, and a name you have already is told`() {
        start()
        menu()
        choose("New shelf")
        there(field)
        page.onNodeWithText("Friends who can see your library see your shelves too.").assertExists()
        page.onNodeWithText("Description").assertDoesNotExist()
        named("Save").performClick()
        there(hasText("Give the shelf a name."))
        page.onNode(field).performTextInput("cozy ")
        gone(hasText("Give the shelf a name."))
        named("Save").performClick()
        there(hasText("You already have a shelf with that name."))
        page.onNode(field).performTextReplacement("  Cozy   fantasy ")
        named("Save").performClick()
        there(shelf("Cozy fantasy, 0 books"))
        gone(field)
        assertTrue("addShelf Cozy fantasy" in service.asked)
    }

    @Test fun `a shelf that couldn't be made keeps the name you typed`() {
        start()
        service.before = { if (it.startsWith("addShelf")) throw BackendError(null, "offline", "") }
        menu()
        choose("New shelf")
        there(field)
        page.onNode(field).performTextInput("Beach")
        named("Save").performClick()
        there(hasText(BookActions.OFFLINE))
        page.onNode(field).assert(hasText("Beach"))
        named("Cancel").performClick()
        there(hasText("Discard what you wrote?"))
        named("Discard").performClick()
        gone(field)
        page.onNode(shelf("All books, 4 books")).assertExists()
    }

    @Test fun `renaming, with a description, and what's typed stays when the phone turns`() {
        val again = StateRestorationTester(page)
        again.setContent { App() }
        there(shelf("All books, 4 books"))
        open("Cozy (2)", "Cozy, 2 books")
        menu()
        choose("Rename this shelf")
        there(field)
        page.onNode(field and hasText("Cozy")).performTextReplacement("Rainy")
        page.onNode(field and hasText("For rainy days")).performTextReplacement("x".repeat(301))
        again.emulateSavedInstanceStateRestore()
        there(field and hasText("Rainy"))
        named("Save").performClick()
        there(hasText("That's 301 characters. A description can have 300."))
        page.onNode(field and hasText("x", substring = true)).performTextReplacement(" ")
        named("Save").performClick()
        there(shelf("Rainy, 2 books"))
        gone(field)
        told("changeShelf s1 Rainy null")
        page.onNodeWithText("For rainy days").assertDoesNotExist()
    }

    /** On the shelf's own page. */
    private fun audience() {
        menu()
        choose("Share this shelf")
        val who = hasContentDescription("Who can see it", substring = true) and hasClickAction()
        there(who)
        page.onNode(who).performClick()
        there(hasText("Who can see “Cozy”?"))
    }
    private fun answer(words: String) = page.onNode(isSelectable() and hasText(words))

    @Test fun `who can see a shelf is picked with a tap`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        audience()
        answer("Same as my library (friends and clubmates)").assert(isSelected())
        answer("Anyone with the link").assert(!isSelected())
        page.everyTargetIsBigEnough()
        answer("Only me").assert(hasText("Nobody else can open it, and it can't be shared.")).performClick()
        told("changeAudience s1 private")
        there(isSelectable() and isSelected() and hasText("Only me"))
        named("Close").performClick()
        gone(hasText("Who can see “Cozy”?"))
        there(hasContentDescription("Who can see it: Only me. Choose another"))
        // Its name's sheet doesn't promise it to your friends then.
        named("Rename this shelf").performClick()
        there(hasText("Nobody else can open it, and it can't be shared."))
        page.onAllNodes(hasText("Friends who can see your library see your shelves too.")).assertCountEquals(0)
    }

    @Test fun `a shelf's own page is under its books, and Back leads to them`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        menu()
        choose("Share this shelf")
        there(hasText("Your shelf · 2 books"))
        named("Back").performClick()
        there(shelf("Cozy, 2 books"))
        gone(hasText("Your shelf · 2 books"))
    }

    @Test fun `it follows who sees your library, and one that anyone can open says so`() {
        service.settings = AccountSettings(shelfVisibility = "only_me")
        service.mine = service.mine.map { if (it.id == "s1") it.copy(audience = "link") else it }
        start()
        open("Cozy (2)", "Cozy, 2 books")
        audience()
        there(isSelectable() and hasText("Same as my library (only me)"))
        answer("Anyone with the link").assert(isSelected())
        answer("Only me").performClick()
        there(isSelectable() and isSelected() and hasText("Only me"))
        // It can go back to what it was.
        answer("Anyone with the link").performClick()
        told("changeAudience s1 link")
    }

    @Test fun `who sees it goes back when it can't be saved, and says so`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        audience()
        service.before = { if (it.startsWith("changeAudience")) throw BackendError(500, "", "") }
        answer("Only me").performClick()
        there(hasText("That didn't save. Try again."))
        answer("Same as my library (friends and clubmates)").assert(isSelected())
    }

    @Test fun `a shelf that went meanwhile takes its name's sheet along, and says so`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        menu()
        choose("Rename this shelf")
        there(field)
        page.onNode(field and hasText("Cozy")).performTextReplacement("Rainy")
        service.mine = service.mine.drop(1)
        named("Save").performClick()
        there(hasText("That shelf isn't there anymore."))
        gone(field)
        there(shelf("All books, 4 books"))
    }

    @Test fun `deleting asks, and your books stay`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        menu()
        choose("Delete this shelf")
        there(hasText("Delete “Cozy”?"))
        page.onNodeWithText("Its books stay in your library.").assertExists()
        assertTrue(service.asked.none { it.startsWith("removeShelf") })
        named("Delete shelf").performClick()
        there(shelf("All books, 4 books"))
        told("removeShelf s1")
        menu()
        there(choice("Loaned (1)"))
        gone(choice("Cozy (2)"))
    }

    @Test fun `a shelf that couldn't be deleted is back, open as it was`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("removeShelf")) {
                answer.await()
                throw BackendError(500, "", "")
            }
        }
        menu()
        choose("Delete this shelf")
        named("Delete shelf").performClick()
        there(shelf("All books, 4 books"))
        answer.complete(Unit)
        there(hasText("That didn't save."))
        named("OK").performClick()
        there(shelf("Cozy, 2 books"))
    }

    private fun rows() = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNodes().sortedBy { it.boundsInRoot.top }.map { it.config[SemanticsProperties.Text].first().text }
    private fun arrange() {
        start()
        menu()
        choose("Reorder shelves")
        there(hasText("Drag the handles. Friends see your shelves in this order too."))
        assertEquals(listOf("Cozy", "Loaned", "Someday"), rows())
    }

    @Test fun `a shelf is dragged by its handle to another place`() {
        arrange()
        val high = page.onNodeWithContentDescription("Move Cozy").getUnclippedBoundsInRoot().run { bottom - top }
        page.onNodeWithContentDescription("Move Cozy").performTouchInput { swipe(center, center + Offset(0f, (high * 1.4f).toPx()), 400) }
        page.waitForIdle()
        assertEquals(listOf("Loaned", "Cozy", "Someday"), rows())
        page.onNodeWithContentDescription("Move Someday").performTouchInput { swipe(center, center - Offset(0f, (high * 5).toPx()), 400) }
        page.waitForIdle()
        assertEquals(listOf("Someday", "Loaned", "Cozy"), rows())
        assertTrue("only Save keeps it", service.asked.none { it.startsWith("orderShelves") })
        named("Save").performClick()
        gone(hasText("Reorder shelves"))
        told("orderShelves s3,s2,s1")
        menu()
        page.waitUntil(5_000) {
            page.waitForIdle()
            val order = listOf("Someday (0)", "Loaned (1)", "Cozy (2)").map { page.onNode(choice(it)).getUnclippedBoundsInRoot().top }
            order == order.sorted()
        }
    }

    @Test fun `held at the edge of the sheet, a shelf goes past those that didn't fit`() {
        service.mine = List(40) { MyShelf("s$it", "Shelf $it") }
        start()
        menu()
        choose("Reorder shelves")
        val handle = page.onNodeWithContentDescription("Move Shelf 0")
        there(hasContentDescription("Move Shelf 0"))
        page.waitForIdle()
        val low = page.onAllNodes(isRoot())[0].getUnclippedBoundsInRoot().bottom
        page.mainClock.autoAdvance = false // While one is held, the sheet looks at every frame.
        handle.performTouchInput { down(center); moveBy(Offset(0f, 60f)) }
        handle.performTouchInput { moveBy(Offset(0f, (low - 160.dp).toPx())) }
        page.mainClock.advanceTimeBy(15_000)
        handle.performTouchInput { up() }
        page.mainClock.autoAdvance = true
        page.waitForIdle()
        handle.assertIsDisplayed()
        named("Save").performClick()
        told("orderShelves ${(List(39) { it + 1 } + 0).joinToString(",") { "s$it" }}")
    }

    @Test fun `and without dragging, from its handle's menu or TalkBack's own`() {
        arrange()
        named("Move Cozy").performClick()
        page.onNode(choice("Move up")).assertDoesNotExist()
        choose("Move to the end")
        page.waitForIdle()
        assertEquals(listOf("Loaned", "Someday", "Cozy"), rows())
        val actions = page.onNode(hasText("Cozy") and SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNode().config[SemanticsActions.CustomActions]
        assertEquals(listOf("Move up", "Move to the top"), actions.map { it.label })
        page.runOnUiThread { actions.first().action() }
        page.waitForIdle()
        assertEquals(listOf("Loaned", "Cozy", "Someday"), rows())
        page.everyTargetIsBigEnough()
    }

    @Test fun `an order that couldn't be saved is told in the sheet, and stays there`() {
        arrange()
        service.before = { if (it.startsWith("orderShelves")) throw BackendError(null, "offline", "") }
        named("Move Cozy").performClick()
        choose("Move down")
        named("Save").performClick()
        there(hasText(BookActions.OFFLINE))
        assertEquals(listOf("Loaned", "Cozy", "Someday"), rows())
    }

    @Test fun `while you pick books the shelf stays`() {
        start()
        open("Cozy (2)", "Cozy, 2 books")
        named("Filter and view").performClick()
        page.onNode(hasText("Select books") and hasClickAction()).performScrollTo().performClick()
        there(hasText("None selected"))
        page.onNode(hasContentDescription("Shelf")).assertIsNotEnabled()
        named("Select all").performClick()
        there(hasText("2 selected"))
    }

    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi", fontScale = 2f)
    fun `on a small phone with the largest text a long name leaves room for the rest`() {
        service.mine = listOf(MyShelf("s1", "Stories of the sea, of islands and of everyone who left them", "For rainy days", listOf("Emma")))
        start()
        open("Stories of the sea, of islands and of everyone who left them (1)", "Stories of the sea, of islands and of everyone who left them, 1 book")
        for (what in listOf("Search your library", "Filter and view")) page.onNodeWithContentDescription(what).assertIsDisplayed()
        assertTrue(page.onNodeWithContentDescription("Filter and view").getUnclippedBoundsInRoot().right <= 340.5.dp)
        page.everyTargetIsBigEnough()
        menu()
        page.onNode(choice("Reorder shelves")).assertDoesNotExist()
        choose("Rename this shelf")
        there(field)
        page.onNode(field and hasText("For rainy days")).performScrollTo().assertIsDisplayed()
        page.everyTargetIsBigEnough()
    }
}
