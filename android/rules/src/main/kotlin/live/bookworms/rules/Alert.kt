package live.bookworms.rules

import java.security.MessageDigest

/**
 * News the website sent to this phone, for the app to show (src/lib/notify/fcm.ts). [id]: the news'
 * own. A later one of the same [group] takes its place, as in the app's list. [path]: the website's
 * way to what it's about.
 */
data class Alert(val id: String, val title: String, val body: String?, val kind: String, val group: String, val path: String?) {
    val category: NotifyCategory get() = NotifyCategory.of(kind)

    /** The chat that a message came in. */
    val conversation: String? get() = if (Notification.isMessage(kind)) (AppPlace.ofAlert(kind, path) as? AppPlace.Chat)?.id else null

    companion object {
        /** Null for one that can't be shown, or is for anybody but [userId] on the phone with this [address]. */
        fun of(data: Map<String, String>, userId: String, address: String): Alert? {
            fun said(key: String) = data[key]?.takeIf(String::isNotBlank)
            if (said("reader") != mark(userId, address)) return null
            val id = said("id") ?: return null
            return Alert(id, said("title") ?: return null, said("body"), said("kind").orEmpty(), said("group") ?: id, said("href"))
        }

        /** Whose an alert is, without naming them to Google (readerMark on the website). */
        fun mark(userId: String, address: String): String =
            MessageDigest.getInstance("SHA-256").digest("$userId:$address".toByteArray()).joinToString("") { "%02x".format(it) }.take(16)
    }
}
