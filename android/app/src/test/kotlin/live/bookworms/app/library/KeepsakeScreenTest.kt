package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isNotEnabled
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowSystemClock

/** Your keepsakes on the Library's shelves: seen up close, moved and put away. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w600dp-h1200dp-xhdpi")
class KeepsakeScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 40.0), row("Emma", "want_to_read"), row("Fog", "finished", rating = 8, finished = "2026-02-01"))
        earned = listOf(Keepsake.Plant, Keepsake.Cat, Keepsake.Mug)
    }
    private val places = Places().apply { select(Tab.Library) }
    private val account = Account(ME, "sam@example.com")
    private val copies = copiesHere()
    private var wide by mutableStateOf(411.dp)

    /** The plant is the second one out, so it stands on the second shelf until it's moved. */
    private val oak = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Cat, Keepsake.Plant))
    private val plant = keepsake("Plant")

    private fun start(look: ShelfLook = oak) {
        service.built = look
        page.setContent { BookWormsTheme { Box(Modifier.width(wide)) { MainScreen(service, copies, account, places) {} } } }
        there(book("Piranesi"))
        until { "bookcase" in service.asked }
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun named(name: String) = hasClickAction() and (hasContentDescription(name) or hasText(name))
    private fun row(name: String) = hasClickAction() and hasText(name)
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun keepsake(name: String) = hasContentDescription("$name, a keepsake from the", substring = true)
    /** One of the shelves on its card. */
    private fun shelf(name: String) = row(name) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton)
    private fun menu(name: String) = row(name) and hasAnyAncestor(isPopup())
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun hold(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnLongClick)
    }
    private fun bounds(what: SemanticsMatcher): Rect {
        page.onNode(hasScrollToNodeAction()).performScrollToNode(what)
        return page.onNode(what).fetchSemanticsNode().boundsInRoot
    }
    private fun options(pick: () -> Unit) {
        tap(hasContentDescription("Filter and view"))
        there(hasText("Show as"))
        pick()
    }
    private val sent get() = service.asked.filter { it.startsWith("moveKeepsake") || it.startsWith("putAway") }

    // On the shelf

    @Test fun `beside a book, both end on one line at every width`() {
        start()
        there(plant)
        for (width in 405..420) {
            wide = width.dp
            page.waitForIdle()
            assertEquals("$width wide", bounds(book("Fog")).bottom, bounds(plant).bottom, 0.01f)
        }
    }

    @Test fun `TalkBack says what it is, once`() {
        start()
        there(plant)
        assertEquals(listOf(listOf("Plant, a keepsake from the On a roll stamp")), page.onAllNodes(plant).fetchSemanticsNodes().map { it.config[SemanticsProperties.ContentDescription] })
        val says = page.onNode(plant).fetchSemanticsNode().config
        assertEquals(listOf("Look closer", "More options"), listOf(says[SemanticsActions.OnClick].label, says[SemanticsActions.OnLongClick].label))
    }

    @Test fun `a list has none`() {
        start()
        there(plant)
        options { tap(named("List")) }
        gone(plant)
    }

    @Test fun `while you pick several books, one does nothing`() {
        start()
        there(plant)
        options { tap(row("Select books")) }
        gone(hasText("Show as"))
        there(plant)
        there(plant and isNotEnabled())
        assertFalse(SemanticsActions.OnLongClick in page.onNode(plant).fetchSemanticsNode().config)
    }

    // Up close

    private fun open() {
        tap(plant)
        there(hasText("Earned by: read 7 days in a row", substring = true))
    }
    private val closed = hasText("Earned by:", substring = true)

    @Test fun `a tap shows it up close, with where it comes from and where it stands`() {
        start()
        open()
        there(hasText("A keepsake from the On a roll stamp", substring = true))
        there(row("Move to") and hasText("Automatic, now on Read"))
        tap(named("Close"))
        gone(closed)
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `moved from there, it stands on the other shelf at once`() {
        start()
        open()
        tap(row("Move to"))
        there(shelf("Automatic") and isSelected())
        tap(shelf("Reading now"))
        gone(closed)
        until { sent == listOf("moveKeepsake plant reading") }
        there(hasText("Plant moved to Reading now"))
        assertEquals("beside what you're reading", bounds(book("Piranesi")).bottom, bounds(plant).bottom, 0.01f)
        open()
        there(row("Move to") and hasText("Reading now"))
    }

    @Test fun `it can find its own shelf again`() {
        start(oak.moving(Keepsake.Plant, KeepsakeSpot("reading")))
        open()
        tap(row("Move to"))
        there(shelf("Reading now") and isSelected())
        tap(shelf("Automatic"))
        until { sent == listOf("moveKeepsake plant anywhere") }
        there(hasText("Plant finds its own shelf now"))
        there(plant)
        assertEquals(bounds(book("Fog")).bottom, bounds(plant).bottom, 0.01f)
    }

    @Test fun `picking the shelf it's on changes nothing`() {
        start(oak.moving(Keepsake.Plant, KeepsakeSpot("reading", "piranesi")))
        open()
        tap(row("Move to"))
        tap(shelf("Reading now") and isSelected())
        gone(closed)
        assertEquals("it keeps its place there", emptyList<String>(), sent)
    }

    @Test fun `put away, it's gone from the shelf`() {
        start()
        open()
        tap(row("Put away"))
        gone(plant)
        until { sent == listOf("putAway plant") }
        there(hasText("Plant put away"))
        assertEquals(listOf(Keepsake.Cat), service.built.keepsakes)
    }

    @Test fun `what can't be saved goes back, and says so`() {
        start()
        service.before = { if (it.startsWith("putAway")) throw BackendError(500, "x", "No") }
        open()
        tap(row("Put away"))
        there(hasText("Couldn't put the plant away."))
        tap(named("OK"))
        gone(hasText("Couldn't put the plant away."))
        there(plant)
        page.onNodeWithText("Plant put away").assertDoesNotExist()
        service.before = { if (it.startsWith("moveKeepsake")) throw BackendError(500, "x", "No") }
        hold(plant)
        tap(menu("Move to"))
        tap(menu("Reading now"))
        there(hasText("Couldn't move the plant."))
    }

    @Test fun `it leads to Bookcase look`() {
        start()
        open()
        tap(row("Bookcase look"))
        gone(closed)
        there(hasText("Shelf style"))
    }

    @Test fun `held, it has the same in a menu`() {
        start()
        hold(plant)
        there(menu("Move to") and hasText("Automatic, now on Read"))
        tap(menu("Move to"))
        there(menu("Automatic") and isSelected())
        tap(menu("Reading now"))
        until { sent == listOf("moveKeepsake plant reading") }
        there(hasText("Plant moved to Reading now"))
        hold(plant)
        tap(menu("Put away"))
        gone(plant)
        until { sent.last() == "putAway plant" }
        hold(keepsake("Cat"))
        tap(menu("Bookcase look"))
        there(hasText("Shelf style"))
    }

    @Test fun `among spines too`() {
        start()
        options { tap(named("Spines")) }
        tap(named("Close"))
        gone(hasText("Show as"))
        until { bounds(book("Fog")).run { height > 3 * width } }
        hold(plant)
        there(menu("Put away"))
        tap(menu("Move to"))
        tap(menu("Reading now"))
        until { sent == listOf("moveKeepsake plant reading") }
        open()
    }

    @Test fun `put away on another phone meanwhile, its card closes`() {
        start()
        open()
        service.built = service.built.copy(keepsakes = listOf(Keepsake.Cat))
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        ShadowSystemClock.advanceBy(Duration.ofMinutes(2))
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        gone(closed)
        gone(plant)
    }

    @Test fun `its card is still open when the phone was turned`() {
        service.built = oak
        val turned = StateRestorationTester(page)
        turned.setContent { BookWormsTheme { MainScreen(service, copies, account, places) {} } }
        open()
        turned.emulateSavedInstanceStateRestore()
        there(closed)
    }
}
