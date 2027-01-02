package live.bookworms.app.push

import android.app.NotificationManager
import android.content.Context
import android.content.SharedPreferences
import androidx.test.core.app.ApplicationProvider
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.rules.Alert
import live.bookworms.rules.PushAsk.Place
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private const val OTHER = "22222222-2222-4222-8222-222222222222"

/** Whether alerts come to this phone, and for whom. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class AlertsTest {
    private val service = FakeBackend()
    private val line = PretendLine()
    private val says = PretendSays()
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val told = context.getSharedPreferences("alerts", Context.MODE_PRIVATE)
    private var clock = Instant.parse("2027-01-02T12:00:00Z")

    private fun TestScope.alerts(says: PhoneSays = this@AlertsTest.says) = Alerts(line, says, told, { service }, backgroundScope, "0.1 (1)", AlertTray(context), { clock }, { ZoneId.of("UTC") }).also { runCurrent() }
    private fun phones() = service.asked.filter { "Phone" in it }
    private fun asked() = phones().also { service.asked.clear() }

    /** Alerts are on, and this phone is on the list. */
    private fun TestScope.on(): Alerts = alerts().also {
        it.entered(ME)
        says.allows = true
        it.answered(true)
        runCurrent()
        assertEquals(listOf("registerPhone ${line.number} 0.1 (1)"), asked())
        line.asked.clear()
    }

    private fun TestScope.look(alerts: Alerts) {
        alerts.look()
        runCurrent()
    }

    // Before a yes

    @Test fun `nobody is told of this phone before a yes`() = runTest {
        val alerts = alerts()
        alerts.entered(ME)
        look(alerts)
        alerts.moved("phone_two-0123456789")
        runCurrent()
        assertEquals(AlertState.NotAsked, alerts.state.value)
        assertEquals(emptyList<String>(), line.asked + phones())
        assertNull(alerts.whose())
    }

    @Test fun `without Google's services, or in a copy without push, there's nothing to ask`() = runTest {
        for ((reach, state) in listOf(Reach.NoGoogle to AlertState.NoGoogle, Reach.Nowhere to AlertState.Nowhere)) {
            line.reach = reach
            says.allows = true
            val alerts = alerts()
            alerts.entered(ME)
            look(alerts)
            assertEquals(state, alerts.state.value)
            assertFalse(alerts.asks(Place.Club))
            alerts.leaving()
            alerts.left()
            runCurrent()
        }
        assertEquals(emptyList<String>(), line.asked + phones())
    }

    @Test fun `before Android 13 the yes is the reader's own`() = runTest {
        val old = PretendSays(allows = true, mustAsk = false)
        val alerts = alerts(old)
        alerts.entered(ME)
        look(alerts)
        assertEquals(AlertState.NotAsked, alerts.state.value)
        assertEquals(emptyList<String>(), phones())
        alerts.answered(true)
        runCurrent()
        assertEquals(AlertState.On, alerts.state.value)
        assertEquals(1, phones().size)
        // Also after the app was closed.
        assertEquals(AlertState.On, alerts(old).state.value)
        old.allows = false
        assertEquals(AlertState.Off, alerts(old).state.value)
    }

    // The app's own card

    @Test fun `the card's answer counts in every place, and after the app was closed`() = runTest {
        val alerts = alerts()
        assertTrue(alerts.asks(Place.Home))
        alerts.seen(Place.Club)
        assertEquals(listOf(Place.Club), Place.entries.filter(alerts::asks))
        alerts.notNow()
        assertEquals(emptyList<Place>(), Place.entries.filter(alerts::asks))
        clock += java.time.Duration.ofDays(14)
        val again = alerts()
        assertEquals(listOf(Place.Club, Place.Vote, Place.Chat), Place.entries.filter(again::asks))
        assertTrue(again.ask.value.isLast)
    }

    @Test fun `after any answer to Android there's no card anymore`() = runTest {
        val alerts = alerts()
        alerts.answered(false)
        assertEquals(AlertState.Off, alerts.state.value)
        assertFalse(alerts.asks(Place.Club))
        assertEquals(AlertState.Off, alerts().state.value)
        assertEquals(emptyList<String>(), line.asked + phones())
        // Switched on in Android's settings, and off again there.
        says.allows = true
        look(alerts)
        assertEquals(AlertState.On, alerts.state.value)
        says.allows = false
        look(alerts)
        assertEquals(AlertState.Off, alerts.state.value)
    }

    @Test fun `switched on and off in Android's settings without ever being asked, it isn't asked either`() = runTest {
        says.allows = true
        assertEquals(AlertState.On, alerts().state.value)
        says.allows = false
        assertEquals(AlertState.Off, alerts().state.value)
    }

    // On the list

    @Test fun `each start puts this phone on the list, and a return doesn't again`() = runTest {
        val alerts = on()
        assertEquals(ME to line.number, alerts.whose())
        look(alerts)
        assertEquals(emptyList<String>(), asked())
        val next = alerts()
        next.entered(ME)
        runCurrent()
        assertEquals(listOf("registerPhone ${line.number} 0.1 (1)"), asked())
    }

    @Test fun `what couldn't be done is done on the next return`() = runTest {
        line.offline()
        val alerts = alerts()
        says.allows = true
        alerts.entered(ME)
        runCurrent()
        assertNull(alerts.whose())
        line.before = {}
        service.before = { if ("Phone" in it) throw BackendError(null, "offline", "") }
        look(alerts)
        assertNull(alerts.whose())
        service.before = {}
        look(alerts)
        assertEquals(ME to line.number, alerts.whose())
    }

    @Test fun `switched off in Android's settings takes the phone off the list, and on puts it back`() = runTest {
        val alerts = on()
        says.allows = false
        service.before = { if ("Phone" in it) throw BackendError(null, "offline", "") }
        look(alerts)
        service.before = {}
        service.asked.clear()
        line.asked.clear()
        look(alerts)
        assertEquals(listOf("unregisterPhone ${line.number}"), asked())
        assertEquals(listOf("hangUp"), line.asked)
        assertNull(alerts.whose())
        says.allows = true
        look(alerts)
        assertEquals(listOf("registerPhone ${line.number} 0.1 (1)"), asked())
    }

    @Test fun `another address takes the old one's place`() = runTest {
        val alerts = on()
        alerts.moved(line.number)
        runCurrent()
        assertEquals(emptyList<String>(), asked())
        line.number = "phone_two-0123456789"
        alerts.moved(line.number)
        runCurrent()
        assertEquals(listOf("registerPhone phone_two-0123456789 0.1 (1)", "unregisterPhone phone_one-0123456789"), asked())
        assertEquals(ME to "phone_two-0123456789", alerts.whose())
    }

    // Leaving

    @Test fun `signing out takes the phone off the list first`() = runTest {
        val alerts = on()
        alerts.leaving()
        assertEquals(listOf("unregisterPhone ${line.number}"), asked())
        assertNull(alerts.whose())
        look(alerts)
        alerts.left()
        look(alerts)
        assertEquals(emptyList<String>(), asked())
        assertEquals(listOf("hangUp"), line.asked)
    }

    @Test fun `signing out doesn't wait for long`() = runTest {
        val alerts = on()
        service.before = { CompletableDeferred<Unit>().await() }
        val before = currentTime
        alerts.leaving()
        assertEquals(3_000, currentTime - before)
        alerts.left()
        runCurrent()
        // Google doesn't know the phone anymore, so the website takes it off.
        assertEquals(listOf("hangUp"), line.asked)
        assertNull(alerts.whose())
        assertNull(alerts().whose())
    }

    @Test fun `one that was still being put on the list goes off it again`() = runTest {
        val alerts = alerts()
        says.allows = true
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("registerPhone")) answer.await() }
        alerts.entered(ME)
        runCurrent()
        val leaving = async { alerts.leaving() }
        runCurrent()
        answer.complete(Unit)
        leaving.await()
        alerts.left()
        runCurrent()
        assertEquals("unregisterPhone ${line.number}", asked().last())
        assertNull(alerts.whose())
    }

    @Test fun `nobody gets what one who left was still being put on the list for`() = runTest {
        val alerts = alerts()
        says.allows = true
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("registerPhone")) answer.await() }
        alerts.entered(ME)
        runCurrent()
        alerts.left()
        answer.complete(Unit)
        runCurrent()
        assertNull(alerts.whose())
        assertEquals("hangUp", line.asked.last())
    }

    @Test fun `the service ends the sign-in, and somebody else comes in`() = runTest {
        val alerts = on()
        alerts.left()
        alerts.entered(OTHER)
        runCurrent()
        assertEquals(listOf("registerPhone ${line.number} 0.1 (1)"), asked())
        assertEquals(OTHER to line.number, alerts.whose())
        assertEquals("address", line.asked.last())
    }

    @Test fun `nothing is anybody else's while the phone still has the one before`() = runTest {
        on()
        // The app was closed, and its sign-in with it.
        val next = alerts()
        assertEquals(ME to line.number, next.whose())
        line.offline()
        next.entered(OTHER)
        runCurrent()
        assertNull(next.whose())
        assertEquals(emptyList<String>(), asked())
        assertNull(alerts().whose())
    }

    @Test fun `who comes in while the last one is still being put on the list has the last word`() = runTest {
        val alerts = alerts()
        says.allows = true
        val answer = CompletableDeferred<Unit>()
        var first = true
        service.before = { if (it.startsWith("registerPhone") && first) { first = false; answer.await() } }
        alerts.entered(ME)
        runCurrent()
        alerts.left()
        alerts.entered(OTHER)
        launch { answer.complete(Unit) }
        runCurrent()
        assertEquals(OTHER to line.number, alerts.whose())
        assertEquals("registerPhone ${line.number} 0.1 (1)", asked().last())
        assertEquals("address", line.asked.last())
    }

    /** As the website makes it, for [reader] on this phone. */
    private fun alert(reader: String = ME) = mapOf("id" to "n1", "title" to "Ana Reyes", "kind" to "message", "reader" to Alert.mark(reader, line.number))
    private fun shade() = context.getSystemService(NotificationManager::class.java).activeNotifications.size

    @Test fun `one that comes in the moment they sign out doesn't stay`() = runTest {
        lateinit var alerts: Alerts
        // Google's side is on a thread of its own: they leave after it was seen to be theirs, and before it's shown.
        var leaves = false
        val says = object : PhoneSays {
            override val mustAsk = true
            override val allows: Boolean get() {
                if (leaves) {
                    leaves = false
                    alerts.left()
                }
                return true
            }
        }
        alerts = alerts(says)
        alerts.entered(ME)
        runCurrent()
        alerts.arrived(alert())
        assertEquals(1, shade())
        leaves = true
        alerts.arrived(alert())
        assertNull(alerts.whose())
        assertEquals(0, shade())
    }

    @Test fun `the phone is nobody's before its shade is emptied`() = runTest {
        // The other way around, one that comes in between would stay.
        val alerts = on()
        alerts.arrived(alert())
        var stood = 0
        val listens = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> stood = maxOf(stood, shade()) }
        told.registerOnSharedPreferenceChangeListener(listens)
        alerts.left()
        told.unregisterOnSharedPreferenceChangeListener(listens)
        assertEquals(1, stood)
        assertEquals(0, shade())
    }

    @Test fun `what comes for nobody is called off at Google`() = runTest {
        val alerts = alerts()
        alerts.arrived(emptyMap())
        runCurrent()
        assertEquals(listOf("hangUp"), line.asked)
        on().arrived(emptyMap())
        runCurrent()
        assertEquals(emptyList<String>(), line.asked)
    }
}
