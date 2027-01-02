package live.bookworms.app.settings

import android.provider.Settings
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.push.AlertState
import live.bookworms.app.push.PretendSays
import live.bookworms.app.push.pretendAlerts
import live.bookworms.app.shell.SettingsKey
import live.bookworms.rules.NotifyCategory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf

/** Which news comes by email too: the "Notifications" card in Settings. */
class NewsSwitchesTest : OnSettings() {
    private fun json(words: String): JsonElement = Json.parseToJsonElement(words)
    private fun email(news: String) = called("$news, Email")
    private fun tapEmail(news: String) = email(news).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)

    @Test fun `each kind that can come by email says what it is, and has a switch`() {
        service.settings = AccountSettings(notify = json("""{"meetings":{"email":false},"cheers":{"push":true,"email":true}}"""))
        open()
        heading("Notifications").performScrollTo()
        for (news in NotifyCategory.entries - NotifyCategory.Messages) {
            page.onNode(hasText(news.hint)).assertExists()
            email(news.label).performScrollTo().run { if (news in setOf(NotifyCategory.Replies, NotifyCategory.Friends, NotifyCategory.Cheers)) assertIsOn() else assertIsOff() }
        }
        page.onAllNodes(hasText("Email")).assertCountEquals(8)
        page.onNode(hasText("Everything shows in the app (New for you on Home, and the bell). Club posts never include anything past where you are.")).assertExists()
        listOf("Push", "Mute any chat").forEach { page.onAllNodes(hasText(it, substring = true)).assertCountEquals(0) }
    }

    private fun push(news: String) = called("$news, Push")
    private val turnOn = "Turn on notifications"
    private val allow = "Allow notifications in Android Settings"
    private val noGoogle = "This phone doesn't have Google's services, so alerts can't reach it."
    private fun there(words: String) = page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty()

    @Test fun `where alerts can come each kind has a switch for them too`() {
        alerts = pretendAlerts(service, AlertState.On)
        service.settings = AccountSettings(notify = json("""{"meetings":{"push":false},"cheers":{"push":true}}"""))
        open()
        for (news in NotifyCategory.entries) push(news.label).performScrollTo().run { if (news in setOf(NotifyCategory.Meetings, NotifyCategory.Reviews)) assertIsOff() else assertIsOn() }
        page.onAllNodes(hasText("Push")).assertCountEquals(9)
        page.onAllNodes(hasText("Email")).assertCountEquals(8)
        assertTrue(there("Push needs notifications allowed for Book Worms."))
        listOf(turnOn, allow, noGoogle).forEach { assertFalse(it, there(it)) }
        page.everyTargetIsBigEnough()
        push("Meetings").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        until { sent.isNotEmpty() }
        assertEquals(listOf("saveNotify meetings push true"), sent)
        push("Meetings").assertIsOn()
        email("Meetings").assertIsOn()
    }

    @Test fun `what couldn't be saved is said once, by the kind it's about`() {
        alerts = pretendAlerts(service, AlertState.On)
        open()
        service.before = { if (it.startsWith("saveNotify")) throw BackendError(500, "XX000", "no") }
        push("Meetings").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        appears("Couldn't save the Push switch for Meetings. Try again.")
        page.onAllNodes(hasText("Couldn't save", substring = true)).assertCountEquals(1)
        push("Meetings").assertIsOn()
    }

    @Test fun `before Android was asked there's a button that does`() {
        val says = PretendSays()
        alerts = pretendAlerts(service, AlertState.NotAsked, says)
        open()
        says.allows = true
        alerts!!.look()
        goes(turnOn)
        says.allows = false
        alerts!!.look()
        appears(allow)
        assertFalse(there(turnOn))
    }

    @Test fun `after a no the button leads to Android's settings`() {
        alerts = pretendAlerts(service, AlertState.Off)
        open()
        assertFalse(there(turnOn))
        tap(allow)
        page.waitForIdle()
        val opened = shadowOf(page.activity).nextStartedActivity
        assertEquals(Settings.ACTION_APP_NOTIFICATION_SETTINGS, opened.action)
        assertEquals(page.activity.packageName, opened.getStringExtra(Settings.EXTRA_APP_PACKAGE))
    }

    @Test fun `a phone without Google's services says so`() {
        alerts = pretendAlerts(service, AlertState.NoGoogle)
        open()
        assertTrue(there(noGoogle))
        listOf(turnOn, allow).forEach { assertFalse(it, there(it)) }
    }

    @Test fun `a switch is saved alone, so what another phone chose stays`() {
        service.settings = AccountSettings(notify = json("""{"meetings":{"push":false}}"""))
        open()
        service.settings = service.settings!!.copy(notify = json("""{"meetings":{"push":true},"clubs":{"email":true},"later":{"fax":1}}"""))
        tapEmail("Meetings")
        until { sent.isNotEmpty() }
        assertEquals(listOf("saveNotify meetings email false"), sent)
        assertEquals(json("""{"meetings":{"push":true,"email":false},"clubs":{"email":true},"later":{"fax":1}}"""), service.settings!!.notify)
        email("Meetings").assertIsOff()
        page.onAllNodes(hasText("Couldn't", substring = true)).assertCountEquals(0)
    }

    @Test fun `it shows at once, and goes back with a word when it can't be saved`() {
        open()
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("saveNotify")) {
                answer.await()
                throw BackendError(500, "XX000", "no")
            }
        }
        tapEmail("Your goals")
        email("Your goals").assertIsOn()
        answer.complete(Unit)
        appears("Couldn't save the Email switch for Your goals. Try again.")
        email("Your goals").assertIsOff()
        email("Meetings").assertIsOn()
    }

    // Emails write a meeting's time as it is where you are.

    @Test fun `where the phone is is kept, once it's somewhere else`() {
        service.settings = AccountSettings(timeZone = "Pacific/Auckland")
        open()
        val here = ZoneId.systemDefault().id
        until { service.settings?.timeZone == here }
        assertEquals(listOf("timeZone $here"), service.asked.filter { "timeZone" in it })
    }

    @Test fun `it isn't sent again while you stay, and nothing is said when it can't be`() {
        service.settings = AccountSettings(timeZone = ZoneId.systemDefault().id)
        open()
        page.waitForIdle()
        assertEquals(emptyList<String>(), service.asked.filter { "timeZone" in it })
        service.settings = AccountSettings()
        service.before = { if ("timeZone" in it) throw BackendError(null, "offline", "") }
        called("Back").performSemanticsAction(SemanticsActions.OnClick)
        goes("Who can see my reading")
        page.runOnIdle { places.open(SettingsKey) }
        until { service.asked.any { "timeZone" in it } }
        appears("Who can see my reading")
        page.onAllNodes(hasText("offline", substring = true, ignoreCase = true)).assertCountEquals(0)
        page.onAllNodes(hasText("Couldn't", substring = true)).assertCountEquals(0)
    }
}
