package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.Lifecycle
import java.time.Duration
import kotlinx.coroutines.CompletableDeferred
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
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowSystemClock

/** Setting keepsakes out in Bookcase look. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class KeepsakeChoicesTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 40.0), row("Fog", "finished", finished = "2025-02-01"))
        earned = listOf(Keepsake.Plant, Keepsake.Cat, Keepsake.Mug)
    }
    private val places = Places().apply { select(Tab.Library) }
    private val account = Account(ME, "sam@example.com")
    private val copies = copiesHere()
    private val turned = StateRestorationTester(page)

    private fun start(vararg out: Keepsake, style: ShelfStyle = ShelfStyle.Oak, spots: Map<Keepsake, KeepsakeSpot> = emptyMap(), beforeOpening: () -> Unit = {}) {
        service.built = ShelfLook(style, keepsakes = out.toList(), spots = spots)
        turned.setContent { BookWormsTheme { MainScreen(service, copies, account, places) {} } }
        there(book("Piranesi"))
        until { "bookcase" in service.asked }
        for (keepsake in out) reach(standing(keepsake))
        beforeOpening()
        openLook()
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun named(name: String) = hasClickAction() and (hasContentDescription(name) or hasText(name))
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun standing(keepsake: Keepsake) = hasContentDescription(keepsake.says)
    private fun reach(what: SemanticsMatcher) {
        page.waitForIdle()
        page.onNode(hasScrollToNodeAction()).performScrollToNode(what)
    }
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun openLook() {
        tap(hasContentDescription("Filter and view"))
        there(hasText("Show as"))
        tap(hasText("Bookcase look", substring = true) and hasClickAction())
        gone(hasText("Show as"))
        there(hasText("Shelf style"))
    }
    private fun save() {
        tap(named("Save"))
        gone(hasText("Shelf style"))
    }
    private val asked get() = service.asked.filter { it.startsWith("saveShelf") }

    /** Its button, as TalkBack says it. */
    private fun choice(says: String) = hasClickAction() and hasContentDescription(says)
    private val plant = choice("Plant, On a roll stamp")
    private fun plant(at: Int) = choice("Plant, On a roll stamp, Number $at on the shelf")

    @Test fun `one set out stands on your shelf once it's saved`() {
        start()
        there(hasText("0 of 7 set out"))
        tap(plant)
        there(plant(1) and isSelected())
        there(hasText("1 of 7 set out"))
        assertEquals("nothing before Save", emptyList<String>(), asked)
        save()
        assertEquals(listOf("saveShelfLook oak blur labels plant"), asked)
        reach(standing(Keepsake.Plant))
    }

    @Test fun `they're numbered in the order you set them out`() {
        start(Keepsake.Cat)
        there(choice("Cat, Regular stamp, Number 1 on the shelf"))
        tap(plant)
        there(plant(2))
        tap(choice("Cat, Regular stamp, Number 1 on the shelf"))
        there(plant(1))
        there(choice("Cat, Regular stamp"))
        save()
        assertEquals(listOf("saveShelfLook oak blur labels plant"), asked)
    }

    @Test fun `one you haven't earned says how to, and stays where it is`() {
        start()
        val globe = choice("Globe, Not yet: finish books in 5 different genres")
        there(globe)
        page.onNode(globe).performScrollTo()
        tap(globe)
        val why = hasText("Globe comes with the Explorer stamp: finish books in 5 different genres.")
        there(why and SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
        page.onNode(why).assertIsDisplayed()
        there(hasText("0 of 7 set out"))
        tap(plant)
        gone(why)
    }

    @Test fun `an eighth waits until one is put away`() {
        service.earned = Keepsake.entries
        start(*Keepsake.entries.take(7).toTypedArray())
        there(hasText("7 of 7 set out"))
        val why = hasText("You can set out 7 keepsakes. Put one away first.")
        tap(choice("Cat, Regular stamp"))
        there(why)
        tap(plant(3))
        gone(why)
        tap(choice("Cat, Regular stamp"))
        there(choice("Cat, Regular stamp, Number 7 on the shelf"))
        gone(why)
    }

    @Test fun `they can stand without a shelf style`() {
        start(style = ShelfStyle.None)
        gone(hasText("Shelf edge"))
        tap(plant)
        there(plant(1))
        save()
        assertEquals(listOf("saveShelfLook none blur labels plant"), asked)
    }

    @Test fun `back to how it was, there's nothing to ask`() {
        start(Keepsake.Plant)
        tap(plant(1))
        there(plant)
        tap(named("Cancel"))
        there(hasText("Save your changes?"))
        tap(named("Keep editing"))
        tap(plant)
        there(plant(1))
        tap(named("Cancel"))
        gone(hasText("Shelf style"))
        assertEquals(emptyList<String>(), asked)
    }

    @Test fun `what you set out is still out when the phone was turned`() {
        start(Keepsake.Cat)
        tap(plant)
        there(plant(2))
        turned.emulateSavedInstanceStateRestore()
        there(plant(2))
        save()
        assertEquals(listOf("saveShelfLook oak blur labels cat plant"), asked)
    }

    @Test fun `putting all of them away stays when the phone was turned`() {
        start(Keepsake.Plant)
        tap(plant(1))
        there(plant)
        turned.emulateSavedInstanceStateRestore()
        there(plant)
        there(hasText("0 of 7 set out"))
    }

    @Test fun `a new edge alone leaves your keepsakes and where they stand alone`() {
        val spots = mapOf(Keepsake.Plant to KeepsakeSpot("finished"))
        start(Keepsake.Plant, spots = spots)
        tap(named("Thin with names"))
        save()
        assertEquals(listOf("saveShelfLook oak blur names"), asked)
        assertEquals(listOf(Keepsake.Plant) to spots, service.built.run { keepsakes to this.spots })
    }

    @Test fun `none can be set out while it's being saved`() {
        val answer = CompletableDeferred<Unit>()
        start()
        tap(plant)
        there(plant(1))
        service.before = { if (it.startsWith("saveShelfLook")) answer.await() }
        tap(named("Save"))
        until { asked.isNotEmpty() }
        there(plant(1) and SemanticsMatcher.keyIsDefined(SemanticsProperties.Disabled))
        answer.complete(Unit)
        gone(hasText("Shelf style"))
    }

    @Test fun `one set out on another phone while you choose stays out`() {
        start()
        tap(plant)
        there(plant(1))
        service.built = service.built.copy(keepsakes = listOf(Keepsake.Cat))
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        ShadowSystemClock.advanceBy(Duration.ofMinutes(2))
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        there(choice("Cat, Regular stamp, Number 2 on the shelf"))
        there(plant(1))
        service.built = service.built.copy(keepsakes = listOf(Keepsake.Cat, Keepsake.Mug))
        save()
        assertEquals(listOf(Keepsake.Plant, Keepsake.Cat, Keepsake.Mug), service.built.keepsakes)
        reach(standing(Keepsake.Mug))
    }

    @Test fun `when your account can't be asked which ones you earned, it says so and asks again`() {
        service.before = { if (it == "bookcase") throw BackendError(null, "x", "Offline") }
        start()
        there(hasText("Couldn't load your keepsakes.") and SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
        gone(hasText("of 7 set out", substring = true))
        val times = service.asked.count { it == "bookcase" }
        tap(named("Try again"))
        until { service.asked.count { it == "bookcase" } > times }
        there(hasText("Couldn't load your keepsakes."))
        service.before = {}
        tap(named("Try again"))
        there(hasText("0 of 7 set out"))
        gone(hasText("Couldn't load your keepsakes."))
        tap(plant)
        there(plant(1))
    }

    @Test fun `a stamp you got since your Library loaded counts as it opens`() {
        start(beforeOpening = { service.earned = service.earned + Keepsake.Globe })
        tap(choice("Globe, Explorer stamp"))
        there(choice("Globe, Explorer stamp, Number 1 on the shelf"))
    }

    @Test fun `what you have stays to choose from when it can't be asked as it opens`() {
        start(beforeOpening = { service.before = { if (it == "bookcase") throw BackendError(null, "x", "Offline") } })
        until { service.asked.count { it == "bookcase" } > 1 }
        tap(plant)
        there(plant(1))
        gone(hasText("Couldn't load your keepsakes."))
        // A stamp you just got could be missing, so "Not yet" isn't all it says.
        there(hasText("Couldn't check for new keepsakes.") and SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
        service.before = {}
        service.earned = service.earned + Keepsake.Globe
        tap(named("Try again"))
        gone(hasText("Couldn't check for new keepsakes."))
        there(choice("Globe, Explorer stamp"))
        there(plant(1))
    }

    @Test fun `opening it asks again by itself`() {
        service.before = { if (it == "bookcase") throw BackendError(null, "x", "Offline") }
        start(beforeOpening = { service.before = {} })
        there(hasText("0 of 7 set out"))
    }
}
