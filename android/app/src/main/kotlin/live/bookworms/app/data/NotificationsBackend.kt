package live.bookworms.app.data

import live.bookworms.rules.Badges
import live.bookworms.rules.Notification
import live.bookworms.rules.Seen

/** What's new for you, and that you've seen it. Everything fails with a [BackendError]. */
interface NotificationsBackend {
    /** The newest first, [most] at most. What's waiting in your chats isn't among them. */
    suspend fun notifications(most: Int): List<Notification>

    /** How much is new. Asking also says that you're here, for those who may see when you were last around. */
    suspend fun badges(): Badges

    /** You've read these, or everything there is. Gives back how many are left. */
    suspend fun markRead(ids: List<String>?): Int

    /** You've seen a page that shows it. Gives back how many are left. */
    suspend fun markSeen(where: Seen): Int
}
