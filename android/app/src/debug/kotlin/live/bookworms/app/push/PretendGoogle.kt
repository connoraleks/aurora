package live.bookworms.app.push

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.edit
import com.google.firebase.iid.FirebaseInstanceIdReceiver

/**
 * Stands in for Google in the tests on a phone, once they ask for it: alerts can then be had without
 * a Firebase project. Until then it's [google] that answers. No other build has any of this.
 */
internal class PretendGoogle(app: Context, private val google: PushLine) : PushLine {
    private val told = told(app)
    private val stands get() = told.getBoolean(STANDS, false)

    override val reach: Reach get() = if (stands) Reach.Yes else google.reach
    override suspend fun address(): String = if (stands) ADDRESS else google.address()
    override suspend fun hangUp() = if (stands) Unit else google.hangUp()

    companion object {
        /** AlertsPathTest knows it too. */
        const val ADDRESS = "pretend-phone-0123456789"
        private const val STANDS = "stands"
        private fun told(context: Context) = context.getSharedPreferences("pretend-google", Context.MODE_PRIVATE)

        fun standIn(context: Context) = told(context).edit(commit = true) { putBoolean(STANDS, true) }
    }
}

/**
 * What the tests say to it: [STAND_IN], and [BRING] with what an alert carries. From here on that goes
 * the way of a real one, through Firebase's own receiver, also when the app is closed. It answers that
 * it heard: Android can leave a broadcast out without a word.
 */
internal class PretendGoogleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            STAND_IN -> PretendGoogle.standIn(context)
            BRING -> context.sendBroadcast(
                Intent("com.google.android.c2dm.intent.RECEIVE").setClass(context, FirebaseInstanceIdReceiver::class.java).putExtras(intent),
            )
        }
        if (isOrderedBroadcast) resultCode = HEARD
    }

    companion object {
        const val STAND_IN = "live.bookworms.app.STAND_IN"
        const val BRING = "live.bookworms.app.BRING"

        /** AlertsPathTest knows it too. */
        const val HEARD = 1
    }
}
