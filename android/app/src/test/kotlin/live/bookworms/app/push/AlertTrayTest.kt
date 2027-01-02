package live.bookworms.app.push

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.rules.Alert
import live.bookworms.rules.NotifyCategory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

private const val CHAT = "0b6f1f6e-6b0f-4a53-9d0a-5d5d8a1f0c11"
private const val ADDRESS = "phone_one-0123456789"

/** What stands in the phone's shade, and until when. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class AlertTrayTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val tray = AlertTray(context)

    @Before fun allowed() = shadowOf(manager).setNotificationsEnabled(true)

    private fun message(id: String, words: String, chat: String = CHAT) = Alert(id, "Ana Reyes", words, "message", "chat:$chat", "/messages/$chat")
    private fun news(id: String, title: String, kind: String = "friend_request", group: String = id) = Alert(id, title, null, kind, group, "/friends")
    private fun AlertTray.show(alert: Alert) = show(alert, ME)
    private fun shown() = manager.activeNotifications.map { it.notification.extras.getString(Notification.EXTRA_TITLE) + it.notification.extras.getString(Notification.EXTRA_TEXT)?.let { ": $it" }.orEmpty() }.sorted()

    @Test fun `Android's own settings have the kinds that Settings has, by the same names`() {
        tray.channels()
        val channels = manager.notificationChannels.associateBy { it.id }
        assertEquals(NotifyCategory.entries.associate { it.key to it.label }, channels.mapValues { "${it.value.name}" })
        assertEquals(NotifyCategory.entries.associate { it.key to it.hint }, channels.mapValues { it.value.description })
        assertEquals(listOf("messages"), channels.values.filter { it.importance == NotificationManager.IMPORTANCE_HIGH }.map { it.id })
        assertTrue(channels.values.filter { it.id != "messages" }.all { it.importance == NotificationManager.IMPORTANCE_DEFAULT })
    }

    @Test fun `a chat has one alert, with its latest words, and it sounds again`() {
        tray.show(message("a", "Are you there?"))
        tray.show(message("b", "It rains here."))
        assertEquals(listOf("Ana Reyes: It rains here."), shown())
        manager.activeNotifications.single().notification.run {
            assertEquals("messages", channelId)
            assertEquals(0, flags and Notification.FLAG_ONLY_ALERT_ONCE)
            assertEquals("A phone that hides such things when it's locked hides the words", Notification.VISIBILITY_PRIVATE, visibility)
            assertTrue("It goes when it's tapped", flags and Notification.FLAG_AUTO_CANCEL != 0)
        }
        tray.show(message("c", "Hello", "1b6f1f6e-6b0f-4a53-9d0a-5d5d8a1f0c11"))
        tray.show(news("d", "Mia wants to be friends"))
        tray.show(news("e", "Leo wants to be friends"))
        assertEquals(4, shown().size)
    }

    @Test fun `what's read goes, and the rest stays`() {
        tray.show(message("a", "Are you there?"))
        tray.show(news("d", "Mia wants to be friends"))
        tray.show(news("e", "Leo wants to be friends"))
        val now = Instant.now()
        // It was read before, and then something more came of it.
        tray.read(mapOf("d" to now.minusSeconds(60), "x" to now.plusSeconds(1)))
        assertEquals(3, shown().size)
        tray.read(mapOf("d" to now.plusSeconds(1)))
        assertEquals(listOf("Ana Reyes: Are you there?", "Leo wants to be friends"), shown())
        tray.readAll()
        assertEquals(listOf("Ana Reyes: Are you there?"), shown())
        tray.readChat("1b6f1f6e-6b0f-4a53-9d0a-5d5d8a1f0c11")
        assertEquals(1, shown().size)
        tray.readChat(CHAT)
        assertEquals(emptyList<String>(), shown())
    }

    @Test fun `signing out empties it`() {
        tray.show(message("a", "Are you there?"))
        tray.show(news("d", "Mia wants to be friends"))
        tray.clear()
        assertEquals(emptyList<String>(), shown())
    }

    // For whom

    private fun data(userId: String = ME, address: String = ADDRESS, chat: String = CHAT) =
        mapOf("id" to "a", "title" to "Ana Reyes", "body" to "Are you there?", "kind" to "message", "group" to "chat:$chat", "href" to "/messages/$chat", "reader" to Alert.mark(userId, address))

    private fun alerts(scope: CoroutineScope, line: PretendLine = PretendLine()) =
        Alerts(line, PretendSays(allows = true), context.getSharedPreferences("alerts", Context.MODE_PRIVATE), { FakeBackend() }, scope, "0.1 (1)", tray)

    @Test fun `an alert shows for who's in, and for nobody else`() = runTest {
        val alerts = alerts(backgroundScope)
        alerts.entered(ME)
        runCurrent()
        alerts.arrived(data(userId = "22222222-2222-4222-8222-222222222222"))
        alerts.arrived(data(address = "phone_two-0123456789"))
        alerts.arrived(data() - "reader")
        assertEquals(emptyList<String>(), shown())
        val heard = async { alerts.news.first() }
        runCurrent()
        alerts.arrived(data())
        assertEquals(listOf("Ana Reyes: Are you there?"), shown())
        assertEquals("a", heard.await().id)
        // Only the app's process was started for this one.
        tray.clear()
        alerts(backgroundScope).arrived(data())
        assertEquals(1, shown().size)
    }

    @Test fun `signed out nothing shows, nothing stays, and Google is told`() = runTest {
        val line = PretendLine()
        val alerts = alerts(backgroundScope, line)
        alerts.entered(ME)
        runCurrent()
        alerts.arrived(data())
        alerts.left()
        assertEquals(emptyList<String>(), shown())
        runCurrent()
        line.asked.clear()
        alerts.arrived(data())
        runCurrent()
        assertEquals(emptyList<String>(), shown())
        assertEquals(listOf("hangUp"), line.asked)
    }

    @Test fun `somebody else coming in finds nothing of the one before`() = runTest {
        val alerts = alerts(backgroundScope)
        alerts.entered(ME)
        runCurrent()
        alerts.arrived(data())
        alerts.entered("22222222-2222-4222-8222-222222222222")
        assertEquals(emptyList<String>(), shown())
    }

    @Test fun `the chat in front of you gets none, and opening one takes its alert away`() = runTest {
        val alerts = alerts(backgroundScope)
        alerts.entered(ME)
        runCurrent()
        val other = "1b6f1f6e-6b0f-4a53-9d0a-5d5d8a1f0c11"
        alerts.arrived(data())
        alerts.opens(CHAT)
        assertEquals(emptyList<String>(), shown())
        alerts.arrived(data())
        assertEquals(emptyList<String>(), shown())
        alerts.arrived(data(chat = other))
        assertEquals(1, shown().size)
        // The next one is in front before this one is gone.
        alerts.opens(other)
        alerts.closes(CHAT)
        alerts.arrived(data(chat = other))
        assertEquals(emptyList<String>(), shown())
        alerts.closes(other)
        alerts.arrived(data(chat = other))
        assertEquals(1, shown().size)
    }

    @Test fun `switched off in Android's settings nothing is shown`() = runTest {
        val says = PretendSays(allows = true)
        val alerts = Alerts(PretendLine(), says, context.getSharedPreferences("alerts", Context.MODE_PRIVATE), { FakeBackend() }, backgroundScope, "0.1 (1)", tray)
        alerts.entered(ME)
        runCurrent()
        says.allows = false
        alerts.arrived(data())
        assertFalse(manager.activeNotifications.any())
    }
}
