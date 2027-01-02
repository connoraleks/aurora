package live.bookworms.app.push

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.os.bundleOf
import java.time.Instant
import live.bookworms.app.MainActivity
import live.bookworms.app.R
import live.bookworms.rules.Alert
import live.bookworms.rules.NotifyCategory

/** An alert somebody tapped. [reader]: who it was for. */
data class TappedAlert(val kind: String, val path: String?, val reader: String) {
    companion object {
        private const val TAPPED = "live.bookworms.app.ALERT"

        fun of(intent: Intent): TappedAlert? {
            if (intent.action != TAPPED) return null
            return TappedAlert(intent.getStringExtra("kind").orEmpty(), intent.getStringExtra("path"), intent.getStringExtra("reader") ?: return null)
        }

        internal fun intent(context: Context, alert: Alert, reader: String) = Intent(context, MainActivity::class.java).apply {
            action = TAPPED
            // Android takes two that only differ in what they carry for the same one.
            identifier = alert.group
            putExtra("kind", alert.kind)
            putExtra("path", alert.path)
            putExtra("reader", reader)
        }
    }
}

/**
 * Book Worms' alerts in the phone's shade. News of one group has one alert, whose words are the
 * latest, so a chat never fills the shade. Android's own settings list the kinds there are, by the
 * names they have in Settings.
 */
class AlertTray(private val context: Context) {
    private val shade = NotificationManagerCompat.from(context)
    private var named = false

    /** The kinds, for Android's settings. Each keeps what was chosen for it there. */
    fun channels() {
        if (named) return
        named = true
        shade.createNotificationChannelsCompat(NotifyCategory.entries.map {
            val loud = if (it == NotifyCategory.Messages) NotificationManagerCompat.IMPORTANCE_HIGH else NotificationManagerCompat.IMPORTANCE_DEFAULT
            NotificationChannelCompat.Builder(it.key, loud).setName(it.label).setDescription(it.hint).build()
        })
    }

    fun show(alert: Alert, reader: String) {
        channels()
        val tap = PendingIntent.getActivity(context, 0, TappedAlert.intent(context, alert, reader), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val message = alert.category == NotifyCategory.Messages
        val shown = NotificationCompat.Builder(context, alert.category.key)
            .setSmallIcon(R.drawable.alert)
            .setColor(TILE)
            .setContentTitle(alert.title)
            .setContentText(alert.body)
            .setStyle(alert.body?.let { NotificationCompat.BigTextStyle().bigText(it) })
            .setCategory(if (message) NotificationCompat.CATEGORY_MESSAGE else NotificationCompat.CATEGORY_SOCIAL)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(tap)
            .setWhen(System.currentTimeMillis())
            .setAutoCancel(true)
            .addExtras(bundleOf(ID to alert.id, CHAT to alert.conversation))
            .build()
        try {
            shade.notify(alert.group, ALERT, shown)
        } catch (_: SecurityException) {
            // Switched off in this very moment.
        }
    }

    /** These were read, and when. An alert that came after that is about something newer. */
    fun read(news: Map<String, Instant>) = takeDown { id, _, at -> news[id]?.isAfter(at) == true }

    fun readChat(conversation: String) = takeDown { _, chat, _ -> chat == conversation }

    /** All but messages, which are read in their chats. */
    fun readAll() = takeDown { _, chat, _ -> chat == null }

    fun clear() = shade.cancelAll()

    private fun takeDown(which: (id: String?, chat: String?, at: Instant) -> Boolean) {
        for (one in shade.activeNotifications) {
            val about = one.notification.extras
            if (one.id == ALERT && which(about.getString(ID), about.getString(CHAT), Instant.ofEpochMilli(one.notification.`when`))) shade.cancel(one.tag, one.id)
        }
    }

    private companion object {
        const val ALERT = 1
        const val ID = "live.bookworms.id"
        const val CHAT = "live.bookworms.chat"

        /** The logo's. */
        const val TILE = 0xFFD9645A.toInt()
    }
}
