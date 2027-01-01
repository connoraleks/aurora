package live.bookworms.app.news

import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.io.File
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.WhatsNew
import live.bookworms.app.data.copiesHere
import live.bookworms.app.data.copiesIn
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ImportKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.NewsKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.Tab
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.AppVersions
import live.bookworms.rules.NewsAction
import live.bookworms.rules.NewsItem
import live.bookworms.rules.NewsRelease
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter.from

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class NewsScreensTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        books = listOf(row("Emma", percent = 63.0))
    }
    private val phone = ThisPhone(copiesIn(File(RuntimeEnvironment.getApplication().cacheDir, "phone")), "1.0", null)
    private val copies = copiesHere()
    private val places = Places()
    private val account = Account(ME, "sam@example.com")
    private val turn = StateRestorationTester(page)
    private val tags = NewsItem("Tag your books", "On a book's page, tap Add tag.", "list", NewsAction("Open Library", "library"))

    private fun comes(vararg items: NewsItem) {
        service.news = WhatsNew(listOf(NewsRelease("2026-12-29", "2026-12-29T12:00:00Z", items.toList())), "2026-12-01T00:00:00Z")
    }

    private fun show() = turn.setContent { CompositionLocalProvider(LocalCounts provides counted) { BookWormsTheme { MainScreen(service, copies, account, places, { LocalDateTime.of(2026, 12, 30, 19, 0) }, phone = phone) {} } } }
    private val counted = Counted()
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun isGone(words: String) = page.onAllNodes(hasText(words)).assertCountEquals(0)

    /** On a phone a window over the page takes this from it, and gives it back. Here nothing does. */
    private fun focus(has: Boolean) = page.runOnUiThread {
        ReflectionHelpers.callInstanceMethod<Unit>(page.activity.window.decorView.viewTreeObserver, "dispatchOnWindowFocusChange", from(Boolean::class.java, has))
    }

    /** Long enough for anything that waits for a quiet second. */
    private fun passes(ms: Long) {
        page.mainClock.advanceTimeBy(ms)
        page.waitForIdle()
    }

    @Test fun `what's new comes once, a moment after the app opens`() {
        comes(tags)
        show()
        appears("CONTINUE READING")
        appears("Tag your books")
        page.onNode(isHeading() and hasText("What's new")).assertIsDisplayed()
        page.onNode(hasText("UPDATED DECEMBER 29, 2026")).assertIsDisplayed()
        page.onNode(hasText("On a book's page, tap Add tag.")).assertIsDisplayed()
        page.everyTargetIsBigEnough()
        assertEquals(Screen.WhatsNew, counted.screen)
        button("Continue").performClick()
        goes("Tag your books")
        assertEquals(Screen.Home, counted.screen)
        assertEquals("2026-12-29", runBlocking { phone.seenNews() })
        passes(3_000)
        isGone("Tag your books")
        assertEquals("Closing it is all that happened", Tab.Home, places.tab)
    }

    @Test fun `a button there closes it and goes`() {
        comes(tags, NewsItem("Bring your books", "In a minute.", "download", NewsAction("Import your library", "import")))
        show()
        appears("Bring your books")
        button("Import your library ›").performClick()
        goes("Bring your books")
        until { places.stack(Tab.Home).last() == ImportKey }
    }

    @Test fun `what Android doesn't have or doesn't know has no button`() {
        comes(tags.copy(action = NewsAction("Open League", "league"), icon = "hologram"), tags.copy(title = "From next year", action = NewsAction("Open the moon", "moon")))
        show()
        appears("From next year")
        isGone("Open League ›")
        isGone("Open the moon ›")
    }

    @Test fun `a long one lists a few, and the rest when asked`() {
        comes(*(1..9).map { NewsItem("Thing $it", "How $it.") }.toTypedArray())
        show()
        appears("Thing 6")
        isGone("Thing 7")
        button("Show 3 more").performScrollTo().performClick()
        appears("Thing 9")
        turn.emulateSavedInstanceStateRestore()
        appears("Thing 9")
        isGone("Show 3 more")
    }

    @Test fun `it doesn't come over a sheet you have open`() {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it == "news") held.await() }
        comes(tags)
        show()
        appears("CONTINUE READING")
        page.runOnIdle { places.open(SettingsKey) }
        appears("Send feedback")
        button("Send feedback").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        appears("What were you trying to do, and what happened?")
        focus(false)
        held.complete(Unit)
        passes(3_000)
        isGone("Tag your books")
        called("Cancel").performClick()
        goes("What were you trying to do, and what happened?")
        focus(true)
        appears("Tag your books")
    }

    @Test fun `all of it is in Settings, a day at a time`() {
        service.news = WhatsNew(listOf(NewsRelease("2026-12-29", "2026-12-29T12:00:00Z", listOf(tags)), NewsRelease("2026-10-02", "2026-10-02T12:00:00Z", listOf(NewsItem("Quotes", "Save a line.", action = NewsAction("Open Settings", "settings"))))), null)
        runBlocking { phone.sawNews("2026-12-29") }
        places.open(SettingsKey)
        show()
        appears("What's new")
        button("What's new").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        appears("October 2, 2026")
        page.onNode(isHeading() and hasText("December 29, 2026")).assertIsDisplayed()
        page.everyTargetIsBigEnough()
        button("Open Library ›").performClick()
        page.waitForIdle()
        assertEquals(Tab.Library, places.tab)
    }

    @Test fun `without a connection the page says so, and tries again`() {
        service.before = { if (it == "news") throw BackendError(null, "offline", "") }
        places.open(NewsKey)
        show()
        appears("Couldn't load what's new. Check your connection and try again.")
        service.before = {}
        comes(tags)
        button("Try again").performClick()
        appears("Tag your books")
        assertEquals("2026-12-29", runBlocking { phone.seenNews() })
    }

    @Test fun `Search finds it`() {
        comes(tags)
        runBlocking { phone.sawNews("2026-12-29") }
        show()
        page.runOnIdle { places.find("what's new") }
        appears("What's new")
        page.onNode(hasClickAction() and hasText("What's new")).performClick()
        appears("Tag your books")
    }

    private fun isNewer(oldest: String = "0.9") {
        service.newest = AppVersions.Latest("1.1", oldest, "https://play.example/app")
    }
    private val opened get() = shadowOf(page.activity).nextStartedActivity?.dataString

    @Test fun `a newer version is on Home until you say not now, and in Settings`() {
        isNewer()
        show()
        appears("Book Worms 1.1 is out")
        page.everyTargetIsBigEnough()
        button("Update").performClick()
        assertEquals("https://play.example/app", opened)
        called("Not now").performClick()
        goes("Book Worms 1.1 is out")
        assertEquals("1.1", runBlocking { phone.declined() })
        page.runOnIdle { places.open(SettingsKey) }
        appears("Book Worms 1.1 is out")
        button("Book Worms 1.1 is out").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        assertEquals("https://play.example/app", opened)
    }

    @Test fun `with large text the notice on Home says it in full`() {
        RuntimeEnvironment.setFontScale(2f)
        isNewer()
        show()
        appears("Update to get the newest features and fixes.")
        button("Not now").performClick()
        goes("Book Worms 1.1 is out")
        RuntimeEnvironment.setFontScale(1f)
    }

    @Test fun `with nothing newer there's nothing to say`() {
        show()
        appears("CONTINUE READING")
        until { "newestApp" in service.asked }
        isGone("Update")
        page.runOnIdle { places.open(SettingsKey) }
        appears("Contact support")
        isGone("Update")
    }

    @Test fun `a copy that's too old says so over everything, and can be left`() {
        isNewer(oldest = "1.1")
        comes(tags)
        show()
        appears("Time to update Book Worms")
        page.onNode(isHeading() and hasText("Time to update Book Worms")).assertIsDisplayed()
        passes(3_000)
        isGone("Tag your books")
        page.onNode(hasClickAction() and hasText("Update") and hasAnyAncestor(isDialog())).performClick()
        assertEquals("https://play.example/app", opened)
        button("Not now").performClick()
        goes("Time to update Book Worms")
        // And now there's a quiet moment for the rest.
        appears("Tag your books")
        assertTrue(places.tab == Tab.Home)
        assertNull(runBlocking { phone.declined() })
    }
}
