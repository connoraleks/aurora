package live.bookworms.app.push

import com.google.firebase.messaging.FirebaseMessagingService
import live.bookworms.app.BookWorms

/** What Google brings to this phone, also while the app is closed. */
class PushReceiver : FirebaseMessagingService() {
    private val alerts get() = (application as BookWorms).alerts

    /** It comes on a thread of its own. */
    override fun onRegistered(installationId: String) = mainExecutor.execute { alerts.moved(installationId) }
}
