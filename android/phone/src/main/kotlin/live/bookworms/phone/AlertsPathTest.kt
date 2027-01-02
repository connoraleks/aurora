package live.bookworms.phone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The app asks with its own card whether it may alert them, then Android does, and from then on the phone is on the
 * database's list for them. An alert comes while the app is closed, leads to what it's about and is gone once that's
 * been seen. After signing out the phone is off the list, and what was sent for them still isn't shown to whoever
 * holds the phone now. Google itself is the one thing that's pretended.
 */
@RunWith(AndroidJUnit4::class)
class AlertsPathTest : PhoneTest() {
    private val reader = reader("waiting")
    private val friend = reader("knocking")
    private val stranger = reader("stranger")

    @Test fun anAlertLeadsToWhatItsAboutAndNoneComesToWhoeverIsNext() {
        pretendGoogle("STAND_IN")
        signIn(reader)
        phone.reaches(By.text("Know when a friend writes"))
        assertEquals("A phone was listed before they said yes", 0, listed(reader).size)
        phone.tap(By.desc("Turn on notifications"))
        phone.tap(By.res("com.android.permissioncontroller:id/permission_allow_button"))
        phone.doesNotSee(By.text("Know when a friend writes"))
        phone.until("the phone never got on the list") { listed(reader).map { it.getString("token") to it.getString("platform") } == listOf(ADDRESS to "android") }

        assertEquals("What a stranger reads of it", 0, listed(stranger).size)
        asks("DELETE", "rest/v1/push_devices?token=eq.$ADDRESS", reader = stranger)
        asks("POST", "rest/v1/rpc/unregister_push_device", JSONObject(mapOf("p_token" to ADDRESS)), stranger)
        assertEquals("A stranger took their phone off the list", 1, listed(reader).size)

        val chat = asks("POST", "rest/v1/rpc/open_conversation", JSONObject(mapOf("p_friend" to reader.id)), friend).trim().trim('"')
        asks("POST", "rest/v1/rpc/send_message", JSONObject(mapOf("p_conversation" to chat, "p_body" to WORDS, "p_client_id" to UUID.randomUUID().toString())), friend)
        phone.closeInBackground()
        alert(chat)
        phone.until("the alert never came", within = 30_000) { alerts().size == 1 }
        phone.device.openNotification()
        phone.sees(By.pkg("com.android.systemui").text(FRIEND))
        phone.tap(By.pkg("com.android.systemui").text(WORDS))
        phone.sees(By.pkg(Phone.APP).text(WORDS))
        phone.until("the alert is still there") { alerts().isEmpty() }

        // The app started with the chat, over Home.
        phone.tap(By.desc("Back"))
        signOut()
        phone.until("the phone stayed on the list") { listed(reader).isEmpty() }
        alert(chat)
        // The app has it. That nothing comes of it can only be waited for.
        SystemClock.sleep(5_000)
        assertEquals("Who signed out still gets alerts here", emptyList<String>(), alerts())
    }

    /** Their phones, as the database hands them to [to]. */
    private fun listed(to: Reader) = all("push_devices?select=token,platform", to)

    /** The app's in the phone's shade. */
    private fun alerts() = phone.shell("cmd notification list").lines().filter { "|${Phone.APP}|" in it }

    /** As the website makes it (src/lib/notify/deliver.ts). */
    private fun alert(chat: String) {
        val mark = MessageDigest.getInstance("SHA-256").digest("${reader.id}:$ADDRESS".toByteArray()).joinToString("") { "%02x".format(it) }.take(16)
        pretendGoogle(
            "BRING", "title" to FRIEND, "body" to WORDS, "href" to "/messages/$chat", "id" to UUID.randomUUID().toString(),
            "kind" to "message", "group" to "chat:$chat", "reader" to mark,
        )
    }

    /**
     * Said as from the computer: no app on the phone may. Android looks at that again when the app gets it, which
     * takes as long as the app takes to start, so it's the computer that speaks until the app has heard.
     */
    private fun pretendGoogle(what: String, vararg with: Pair<String, String>) {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.uiAutomation.adoptShellPermissionIdentity("android.permission.DUMP")
        try {
            val heard = CompletableFuture<Int>()
            instrumentation.context.sendOrderedBroadcast(
                Intent("${Phone.APP}.$what").setClassName(Phone.APP, "${Phone.APP}.push.PretendGoogleReceiver")
                    .addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES or Intent.FLAG_RECEIVER_FOREGROUND)
                    .apply { for ((name, value) in with) putExtra(name, value) },
                null,
                object : BroadcastReceiver() {
                    override fun onReceive(context: Context, intent: Intent) {
                        heard.complete(resultCode)
                    }
                },
                null, 0, null, null,
            )
            assertEquals("Whether the app heard $what", HEARD, heard.get(60, TimeUnit.SECONDS))
        } finally {
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }

    private companion object {
        /** As reader.mjs named them. */
        const val FRIEND = "Percival Dunn"
        const val WORDS = "Are you awake?"

        /** PretendGoogle's. */
        const val ADDRESS = "pretend-phone-0123456789"
        const val HEARD = 1
    }
}
