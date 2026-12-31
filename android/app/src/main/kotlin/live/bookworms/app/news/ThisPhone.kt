package live.bookworms.app.news

import java.time.Instant
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.SavedCopies

/**
 * The app on this phone: its [version] and when its code was [builtAt], or null for both when it
 * isn't from a store. What the phone was told stays when you sign out, because it says nothing of
 * you, so it's [kept] apart from what is yours.
 */
class ThisPhone(private val kept: SavedCopies, val version: String?, val builtAt: Instant?) {
    /** The last of what's new that was shown here. */
    suspend fun seenNews(): String? = read(NEWS)

    suspend fun sawNews(id: String) {
        if (id > seenNews().orEmpty()) write(NEWS, id)
    }

    /** The newer version somebody said "Not now" to. */
    suspend fun declined(): String? = read(DECLINED)
    suspend fun decline(version: String) = write(DECLINED, version)

    private suspend fun read(name: String) = kept.read(PHONE, name, String.serializer())
    private suspend fun write(name: String, value: String) = kept.write(PHONE, name, String.serializer(), value)

    private companion object {
        const val PHONE = "phone"
        const val NEWS = "seen-news"
        const val DECLINED = "declined-version"
    }
}
