package live.bookworms.app.push

import android.app.NotificationManager
import android.content.Intent
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainActivity
import live.bookworms.app.auth.PretendApp
import live.bookworms.app.data.ME
import live.bookworms.app.data.PretendService
import live.bookworms.rules.Alert
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private const val ID = "33333333-3333-4333-8333-333333333333"

/** A tapped alert, from the phone's shade to the page. */
@RunWith(RobolectricTestRunner::class)
@Config(application = PretendApp::class, qualifiers = "w411dp-h891dp-xhdpi")
class AlertTapTest {
    @get:Rule val page = createEmptyComposeRule()

    private val app: PretendApp = ApplicationProvider.getApplicationContext()
    private val manager = app.getSystemService(NotificationManager::class.java)

    init {
        app.service.answer("token?grant_type=password", PretendService.session())
    }

    /** What the phone starts when this alert is tapped. */
    private fun tapOn(kind: String, path: String?, reader: String = ME): Intent {
        shadowOf(manager).setNotificationsEnabled(true)
        AlertTray(app).run {
            clear()
            show(Alert("a", "Something new", null, kind, "g", path), reader)
        }
        return shadowOf(manager.activeNotifications.single().notification.contentIntent).savedIntent
    }

    private fun waitFor(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun signIn() = runBlocking { app.backend.signIn("sam@example.com", "a long password") }

    @Test fun `it waits for who it's for, opens once, and Back leads on`() {
        ActivityScenario.launch<MainActivity>(tapOn("message", "/messages/$ID")).use { scenario ->
            waitFor { app.usage.screen == Screen.SignIn }
            signIn()
            waitFor { app.usage.screen == Screen.Chat }
            scenario.recreate()
            waitFor { app.usage.screen == Screen.Chat }
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            waitFor { app.usage.screen == Screen.Home }
            scenario.recreate()
            page.waitForIdle()
            assertEquals("it doesn't come back", Screen.Home, app.usage.screen)
        }
    }

    @Test fun `each kind leads to what it's about, and what nobody knows to your notifications`() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            waitFor { app.usage.screen == Screen.SignIn }
            signIn()
            waitFor { app.usage.screen == Screen.Home }
            val pages = mapOf(
                ("vote_open" to "/clubs/$ID/vote") to Screen.ClubVote, ("recommendation" to "/books/$ID") to Screen.Friends,
                ("something_new" to "/somewhere/new") to Screen.Notifications, ("book_finished" to "/books/$ID") to Screen.Book, ("later" to null) to Screen.Notifications,
                ("message" to "/messages/../../evil") to Screen.Notifications,
            )
            for ((what, screen) in pages) {
                val tap = tapOn(what.first, what.second)
                scenario.onActivity { it.onNewIntent(tap) }
                waitFor { app.usage.screen == screen }
            }
        }
    }

    @Test fun `somebody else who comes in isn't led anywhere`() {
        ActivityScenario.launch<MainActivity>(tapOn("message", "/messages/$ID", reader = "22222222-2222-4222-8222-222222222222")).use {
            waitFor { app.usage.screen == Screen.SignIn }
            signIn()
            waitFor { app.usage.screen == Screen.Home }
            page.waitForIdle()
            assertEquals(Screen.Home, app.usage.screen)
        }
    }
}
