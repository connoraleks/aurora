package live.bookworms.app.shell

import android.content.Intent
import android.net.Uri
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainActivity
import live.bookworms.app.auth.PretendApp
import live.bookworms.app.data.PretendService
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** A tapped link to bookworms.live, from the phone to the page. */
@RunWith(RobolectricTestRunner::class)
@Config(application = PretendApp::class, qualifiers = "w411dp-h891dp-xhdpi")
class LinksInTest {
    @get:Rule val page = createEmptyComposeRule()

    private val app: PretendApp = ApplicationProvider.getApplicationContext()

    init {
        app.service.answer("token?grant_type=password", PretendService.session())
    }

    private fun tapped(address: String) = Intent(Intent.ACTION_VIEW, Uri.parse(address)).addCategory(Intent.CATEGORY_BROWSABLE)
    private fun toTheApp(address: String) = tapped(address).setClass(app, MainActivity::class.java)
    private fun waitFor(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }

    @Test fun `the phone gives the app the pages it has, and nothing else`() {
        fun opens(address: String) = app.packageManager.resolveActivity(tapped(address), 0)?.activityInfo?.name == MainActivity::class.java.name
        val pages = listOf("books/$BOOK", "books/$BOOK?from=mail#replies", "people/ana_reads", "join/ABCDE23456", "shelves/$BOOK", "shelves/$BOOK#replies", "audible", "goal", "clubs/$BOOK/goal", "clubs/$BOOK/goal?year=2027").map { "https://bookworms.live/$it" }
        assertEquals(pages, pages.filter(::opens))
        val others = listOf(
            "https://bookworms.live/", "https://bookworms.live/home", "https://bookworms.live/clubs/$BOOK", "https://bookworms.live/clubs/$BOOK/goal/more", "https://bookworms.live/goals", "https://bookworms.live/audible/more", "https://bookworms.live/bookshelf", "https://bookworms.live/shelves",
            "http://bookworms.live/books/$BOOK", "https://www.bookworms.live/books/$BOOK", "https://bookworms.live.example/books/$BOOK",
        )
        assertEquals(emptyList<String>(), others.filter(::opens))
    }

    @Test fun `a page the app doesn't have goes on to the browser, never back here`() {
        ActivityScenario.launch<MainActivity>(toTheApp("https://bookworms.live/books/add")).use { scenario ->
            scenario.onActivity {
                val on = shadowOf(it).nextStartedActivity
                assertEquals("https://bookworms.live/books/add", on.dataString)
                // Android looks for an app by this, so it finds the browser and not the app that claims the address.
                assertEquals("https:", on.selector?.dataString)
            }
        }
    }

    @Test fun `nothing else is passed on`() {
        for (address in listOf("https://bookworms.example/books/add", "http://bookworms.live/books/add", "content://live.bookworms.app.pictures/x", "intent:#Intent;end")) {
            ActivityScenario.launch<MainActivity>(toTheApp(address)).use { scenario -> scenario.onActivity { assertNull(address, shadowOf(it).nextStartedActivity) } }
        }
    }

    @Test fun `an invite waits for the sign-in and then shows, with your clubs behind it`() {
        app.service.answer("rpc/preview_club_invite", "[]")
        ActivityScenario.launch<MainActivity>(toTheApp("https://bookworms.live/join/ABCDE23456")).use { scenario ->
            waitFor { app.usage.screen == Screen.SignIn }
            runBlocking { app.backend.signIn("sam@example.com", "a long password") }
            waitFor { app.usage.screen == Screen.JoinAClub }
            page.onNode(hasContentDescription("Cancel")).performClick()
            waitFor { app.usage.screen == Screen.Clubs }
            scenario.recreate()
            page.waitForIdle()
            assertEquals("it doesn't come back", Screen.Clubs, app.usage.screen)
        }
    }

    @Test fun `a link to a shelf opens it on Home`() {
        ActivityScenario.launch<MainActivity>(toTheApp("https://bookworms.live/shelves/$BOOK#replies")).use { scenario ->
            waitFor { app.usage.screen == Screen.SignIn }
            runBlocking { app.backend.signIn("sam@example.com", "a long password") }
            waitFor { app.usage.screen == Screen.Shelf }
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            waitFor { app.usage.screen == Screen.Home }
        }
    }

    @Test fun `a link to your clubs' goals waits for the sign-in and then opens, with your clubs behind it`() {
        app.service.answer("rpc/my_clubs", "[]")
        ActivityScenario.launch<MainActivity>(toTheApp("https://bookworms.live/goal")).use { scenario ->
            waitFor { app.usage.screen == Screen.SignIn }
            runBlocking { app.backend.signIn("sam@example.com", "a long password") }
            waitFor { app.usage.screen == Screen.ClubGoal }
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            waitFor { app.usage.screen == Screen.Clubs }
        }
    }

    @Test fun `a link to a book waits for the sign-in and then opens it, once`() {
        ActivityScenario.launch<MainActivity>(toTheApp("https://bookworms.live/books/$BOOK")).use { scenario ->
            waitFor { app.usage.screen == Screen.SignIn }
            runBlocking { app.backend.signIn("sam@example.com", "a long password") }
            waitFor { app.usage.screen == Screen.Book }
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            waitFor { app.usage.screen == Screen.Home }
            scenario.recreate()
            page.waitForIdle()
            waitFor { app.usage.screen == Screen.Home }
        }
    }


    private companion object {
        const val BOOK = "33333333-3333-4333-8333-333333333333"
    }
}
