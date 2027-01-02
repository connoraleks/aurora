package live.bookworms.app.making

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import java.io.File
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.WhatsNew
import live.bookworms.app.data.copiesHere
import live.bookworms.app.data.copiesIn
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.app.news.ThisPhone
import live.bookworms.app.push.TappedAlert
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.NewsAction
import live.bookworms.rules.NewsItem
import live.bookworms.rules.NewsRelease
import live.bookworms.rules.WebLink
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter.from

private const val BY_ITSELF = "A few quick ways to make Book Worms yours."
private const val FIRST = "Step 1 of 6"

/** Every way Make it yours opens, from the app itself. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class MakingOpensTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().apply {
        me = Me("Sam Reed", "sam")
        books = listOf(row("Emma", percent = 63.0))
        news = WhatsNew(listOf(NewsRelease("2026-12-29", "2026-12-29T12:00:00Z", listOf(NewsItem("Make it yours", "All of your look in one place.", action = NewsAction("Open it", "make-it-yours"))))), "2026-12-01T00:00:00Z")
        madeItYours = false
    }
    private val phone = ThisPhone(copiesIn(File(RuntimeEnvironment.getApplication().cacheDir, "phone")), "1.0", null)
    private val copies = copiesHere()
    private val places = Places()
    private val turn = StateRestorationTester(page)

    private fun show() = turn.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places, { LocalDateTime.of(2026, 12, 30, 19, 0) }, phone = phone) {} } }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun there(words: String) = page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = until { there(words) }
    private fun goes(words: String) = until { !there(words) }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun close() = page.onAllNodes(hasContentDescription("Close")).onLast().performClick()
    private fun times(question: String) = service.asked.count { it == question }

    /** Long enough for anything that waits for a quiet second. */
    private fun quiet() {
        page.mainClock.advanceTimeBy(3_000)
        page.waitForIdle()
    }

    @Test fun `it comes by itself once, says why, and What's new waits for the next start`() {
        show()
        appears(BY_ITSELF)
        appears(FIRST)
        until { service.madeItYours }
        turn.emulateSavedInstanceStateRestore()
        appears(BY_ITSELF)
        close()
        goes(FIRST)
        quiet()
        assertFalse(there("All of your look in one place."))
        assertEquals(1, times("sawMakeItYours"))
    }

    @Test fun `had already, What's new comes, and its button opens it without saying why`() {
        service.madeItYours = true
        show()
        appears("All of your look in one place.")
        page.onNode(hasClickAction() and hasText("Open it", substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        appears(FIRST)
        assertFalse(there(BY_ITSELF))
        assertFalse(there("All of your look in one place."))
    }

    @Test fun `it doesn't lie over a page somebody opened meanwhile`() {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "hadMakeItYours") slow.await() }
        show()
        appears("CONTINUE READING")
        page.runOnUiThread { places.follow(WebLink.Person("ana_reads")) }
        appears("Mostly sea stories.")
        slow.complete(Unit)
        quiet()
        assertFalse(there(FIRST))
        assertFalse(service.madeItYours)
        page.runOnUiThread { places.back() }
        quiet()
        assertFalse("not later either", there(FIRST))
        assertFalse("and What's new neither", there("All of your look in one place."))
    }

    @Test fun `it doesn't come after an alert that led to another tab`() {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "hadMakeItYours") slow.await() }
        show()
        appears("CONTINUE READING")
        page.runOnUiThread { places.follow(TappedAlert("friend_request", "/friends", ME)) }
        until { places.tab == Tab.Social }
        slow.complete(Unit)
        quiet()
        assertFalse(there(FIRST))
        assertFalse(service.madeItYours)
    }

    @Test fun `it doesn't come after a link whose page is closed again already`() {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "hadMakeItYours") slow.await() }
        show()
        appears("CONTINUE READING")
        page.runOnUiThread { places.follow(WebLink.Person("ana_reads")) }
        appears("Mostly sea stories.")
        page.runOnUiThread { places.back() }
        slow.complete(Unit)
        quiet()
        assertFalse(there(FIRST))
        assertFalse(service.madeItYours)
    }

    @Test fun `it doesn't come after a link to your own page, which is a tab's first`() {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "hadMakeItYours") slow.await() }
        show()
        appears("CONTINUE READING")
        page.runOnUiThread { places.follow(WebLink.Person("sam")) }
        until { places.tab == Tab.You }
        assertEquals(1, places.stack(Tab.You).size)
        slow.complete(Unit)
        quiet()
        assertFalse(there(FIRST))
        assertFalse(service.madeItYours)
    }

    @Test fun `genres picked there are in Settings behind it, which would save its own over them`() {
        service.madeItYours = true
        service.news = WhatsNew()
        service.profile = service.profile.copy(genres = listOf("Poetry"))
        places.open(SettingsKey)
        show()
        appears("Appearance")
        until { page.onAllNodes(hasText("Favorite genres") and hasText("Poetry")).fetchSemanticsNodes().isNotEmpty() }
        button("Make it yours").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        appears(FIRST)
        button("Horror").performSemanticsAction(SemanticsActions.OnClick)
        until { service.profile.genres == listOf("Poetry", "Horror") }
        close()
        goes(FIRST)
        until { page.onAllNodes(hasText("Favorite genres") and hasText("Poetry, Horror")).fetchSemanticsNodes().isNotEmpty() }
    }

    /** On a phone a window over the page takes this from it, and gives it back. Here nothing does. */
    private fun focus(has: Boolean) = page.runOnUiThread {
        ReflectionHelpers.callInstanceMethod<Unit>(page.activity.window.decorView.viewTreeObserver, "dispatchOnWindowFocusChange", from(Boolean::class.java, has))
    }

    /** The answer comes while something has the screen for so long. */
    private fun answered(whileBusy: Long) {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "hadMakeItYours") slow.await() }
        show()
        appears("CONTINUE READING")
        page.mainClock.autoAdvance = false
        focus(false)
        page.waitForIdle()
        slow.complete(Unit)
        page.waitForIdle()
        page.mainClock.advanceTimeBy(whileBusy)
        focus(true)
        page.waitForIdle()
        page.mainClock.autoAdvance = true
        quiet()
    }

    @Test fun `it waits a moment for what's just going, such as the keyboard you signed in with`() {
        answered(whileBusy = 600)
        appears(FIRST)
    }

    @Test fun `what stays longer has the screen`() {
        answered(whileBusy = 1_500)
        assertFalse(there(FIRST))
        assertFalse(service.madeItYours)
    }

    @Test fun `without an answer nothing comes`() {
        service.before = { if (it == "hadMakeItYours") throw BackendError(null, "offline", "") }
        show()
        appears("CONTINUE READING")
        quiet()
        assertFalse(there(FIRST))
        assertFalse(there("All of your look in one place."))
    }

    @Test fun `Settings and Search open it, and that counts`() {
        service.before = { if (it == "hadMakeItYours") throw BackendError(null, "offline", "") }
        places.open(SettingsKey)
        show()
        appears("Appearance")
        button("Make it yours").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        appears(FIRST)
        assertFalse(there(BY_ITSELF))
        until { service.madeItYours }
        close()
        goes(FIRST)
        page.runOnUiThread { places.find() }
        until { page.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isNotEmpty() }
        page.onNode(hasSetTextAction()).performTextReplacement("make it")
        until { page.onAllNodes(hasClickAction() and hasText("In Book Worms")).fetchSemanticsNodes().isNotEmpty() }
        page.onNode(hasClickAction() and hasText("Make it yours") and hasText("In Book Worms")).performClick()
        appears(FIRST)
        assertEquals("told once", 1, times("sawMakeItYours"))
    }

    @Test fun `what's picked there shows in the app behind it`() {
        show()
        appears(FIRST)
        for (step in 2..3) {
            button("Next").performClick()
            appears("Step $step of 6")
        }
        button("Paper").performScrollTo().performClick()
        until { service.look.theme == "paper" }
        close()
        goes("Step 3 of 6")
        assertEquals("paper", service.look.theme)
    }
}
