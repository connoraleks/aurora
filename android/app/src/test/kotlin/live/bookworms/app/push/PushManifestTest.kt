package live.bookworms.app.push

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Google is told nothing until somebody wants alerts, and never what they do in the app. */
@RunWith(RobolectricTestRunner::class)
class PushManifestTest {
    private val app = ApplicationProvider.getApplicationContext<Context>()
    private val phone = app.packageManager

    @Test fun `nothing of Firebase starts by itself`() {
        val meta = phone.getApplicationInfo(app.packageName, PackageManager.GET_META_DATA).metaData
        assertEquals(false, meta.get("firebase_messaging_auto_init_enabled"))
        assertEquals(false, meta.get("firebase_data_collection_default_enabled"))
        assertEquals(true, meta.get("firebase_messaging_installation_id_enabled"))
        val providers = phone.getPackageInfo(app.packageName, PackageManager.GET_PROVIDERS).providers.orEmpty().map { it.name }
        assertTrue("$providers", providers.none { "firebase" in it })
    }

    @Test fun `no analytics and no advertising id`() {
        val libraries = System.getProperty("libraries")!!.split(",")
        assertTrue(libraries.any { it == "com.google.firebase:firebase-messaging" })
        assertEquals(emptyList<String>(), libraries.filter { "analytics" in it || "play-services-measurement" in it || "ads" in it.substringAfter(':') })
        val asks = phone.getPackageInfo(app.packageName, PackageManager.GET_PERMISSIONS).requestedPermissions.orEmpty().toList()
        assertFalse("$asks", asks.any { "AD_ID" in it })
        assertTrue("$asks", "android.permission.POST_NOTIFICATIONS" in asks)
    }

    @Test fun `only the phone itself may bring an alert`() {
        assertFalse(phone.getServiceInfo(ComponentName(app, PushReceiver::class.java), 0).exported)
    }
}
