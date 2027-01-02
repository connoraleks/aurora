package live.bookworms.app.push

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import live.bookworms.app.BookWorms

/** What Google brings to this phone, also while the app is closed. */
class PushReceiver : FirebaseMessagingService() {
    private val alerts get() = (application as BookWorms).alerts

    /** On a thread of its own. Android may close the app again as soon as this is done. */
    override fun onMessageReceived(message: RemoteMessage) = alerts.arrived(message.data)

    override fun onRegistered(installationId: String) = mainExecutor.execute { alerts.moved(installationId) }
}
