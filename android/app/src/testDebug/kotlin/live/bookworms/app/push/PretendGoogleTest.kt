package live.bookworms.app.push

import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.test.core.app.ApplicationProvider
import com.google.firebase.iid.FirebaseInstanceIdReceiver
import kotlinx.coroutines.runBlocking
import live.bookworms.app.DebugBookWorms
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

/** What stands in for Google on the phones that tests use. */
@RunWith(RobolectricTestRunner::class)
class PretendGoogleTest {
    private val app = ApplicationProvider.getApplicationContext<Application>()
    private val google = PretendLine(Reach.NoGoogle)
    private val line = PretendGoogle(app, google)

    private fun hears(what: Intent) = PretendGoogleReceiver().onReceive(app, what)

    @Test fun `it's Google that answers until a test says otherwise`() = runBlocking {
        assertTrue(app is DebugBookWorms)
        assertEquals(Reach.NoGoogle, line.reach)
        assertEquals(google.number, line.address())
        line.hangUp()
        assertEquals(listOf("address", "hangUp"), google.asked)

        hears(Intent(PretendGoogleReceiver.STAND_IN))
        assertEquals(Reach.Yes, line.reach)
        assertEquals("pretend-phone-0123456789", line.address())
        line.hangUp()
        assertEquals("Google heard of it", 2, google.asked.size)
    }

    @Test fun `an alert goes the way Google's go`() {
        hears(Intent(PretendGoogleReceiver.BRING).putExtra("title", "Ana wrote"))
        val sent = shadowOf(app).broadcastIntents.single()
        assertEquals("com.google.android.c2dm.intent.RECEIVE", sent.action)
        assertEquals(ComponentName(app as Context, FirebaseInstanceIdReceiver::class.java), sent.component)
        assertEquals("Ana wrote", sent.getStringExtra("title"))
    }

    @Test fun `no other app can speak to it`() {
        assertEquals("android.permission.DUMP", app.packageManager.getReceiverInfo(ComponentName(app as Context, PretendGoogleReceiver::class.java), 0).permission)
    }
}
