package live.bookworms.app.auth

import android.content.Intent
import android.net.Uri
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import live.bookworms.app.BookWorms
import live.bookworms.app.MainActivity
import live.bookworms.app.data.Backend
import live.bookworms.app.data.PretendService
import live.bookworms.app.data.Session
import live.bookworms.app.data.SupabaseBackend
import live.bookworms.rules.Screen
import live.bookworms.rules.SignInWords
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** The app with a pretend service on the other end of the line. Everything else is the real thing. */
class PretendApp : BookWorms() {
    val service = PretendService()
    private val keys = TestKeys()
    override fun connect(): Backend = SupabaseBackend(
        url = "https://made-up.supabase.co", key = "publishable", folder = filesDir, keys = keys, engine = service.engine,
        open = browser::open, followsTheApp = false,
    )

    /** What's left once the phone has closed the app: its files. */
    fun closed() = forgetBackend()
}

/** There and back: the browser opens for Google, and its link signs you in. */
@RunWith(RobolectricTestRunner::class)
@Config(application = PretendApp::class, qualifiers = "w411dp-h891dp-xhdpi")
class ProviderReturnTest {
    @get:Rule val page = createEmptyComposeRule()

    private val app: PretendApp = ApplicationProvider.getApplicationContext()

    init {
        app.service.answer("auth/v1/settings", """{"external":{"apple":false,"google":true}}""")
        app.service.answer("grant_type=pkce", PretendService.session())
    }

    private fun link(query: String) = Intent(Intent.ACTION_VIEW, Uri.parse("aurora://auth-callback?$query"), app, MainActivity::class.java)

    /** Lets the main thread have its turns too, which the bare wait does not. */
    private fun waitFor(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String) = waitFor { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }

    private fun toTheBrowser(scenario: ActivityScenario<MainActivity>) {
        appears("Continue with Google")
        assertEquals("What goes wrong here is known to have been here", Screen.SignIn, app.usage.screen)
        page.onNode(hasClickAction() and hasText("Continue with Google")).performClick()
        var opened: Intent? = null
        waitFor { scenario.onActivity { opened = opened ?: shadowOf(it).nextStartedActivity }; opened != null }
        val there = opened!!
        assertEquals("made-up.supabase.co", there.data!!.host)
        assertEquals("aurora://auth-callback", there.data!!.getQueryParameter("redirect_to"))
        // In the app's own task, so coming back closes it.
        assertEquals(0, there.flags and Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    @Test fun `the link signs you in`() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            toTheBrowser(scenario)
            scenario.onActivity { it.onNewIntent(link("code=abc")) }
            waitFor { app.backend.session.value is Session.SignedIn }
            assertTrue("abc" in app.service.asked("grant_type=pkce").single().body)
            waitFor { app.usage.screen == Screen.Home }
        }
    }

    @Test fun `the phone closed the app while the browser was open`() {
        ActivityScenario.launch(MainActivity::class.java).use(::toTheBrowser)
        app.closed()
        ActivityScenario.launch<MainActivity>(link("code=abc")).use {
            waitFor { app.backend.session.value is Session.SignedIn }
        }
    }

    @Test fun `saying no comes back to sign-in and says so`() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            toTheBrowser(scenario)
            scenario.onActivity { it.onNewIntent(link("error=access_denied&error_description=The+user+denied")) }
            appears(SignInWords.CANCELED)
            page.onNodeWithText("Welcome in").assertIsDisplayed()
            assertTrue(app.service.asked("grant_type=pkce").isEmpty())
        }
    }

    @Test fun `a link nobody asked for signs nobody in`() {
        ActivityScenario.launch<MainActivity>(link("code=abc")).use {
            appears(SignInWords.SERVER_DOWN)
            assertTrue(app.service.asked("grant_type=pkce").isEmpty())
        }
    }

    @Test fun `the same link isn't used again when the phone turns or the app is opened from Recents`() {
        ActivityScenario.launch<MainActivity>(link("error=access_denied")).use { scenario ->
            appears(SignInWords.CANCELED)
            page.onNode(hasSetTextAction() and hasText("Email")).performTextInput("sam@")
            page.onNode(hasClickAction() and hasText("Continue")).performClick()
            appears(SignInWords.BAD_EMAIL)
            scenario.recreate()
            page.waitForIdle()
            page.onNodeWithText(SignInWords.BAD_EMAIL).assertIsDisplayed()
        }
        app.closed()
        ActivityScenario.launch<MainActivity>(link("error=access_denied").addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY)).use {
            appears("Welcome in")
            page.waitForIdle()
            assertTrue(page.onAllNodes(hasText(SignInWords.CANCELED)).fetchSemanticsNodes().isEmpty())
        }
    }
}
