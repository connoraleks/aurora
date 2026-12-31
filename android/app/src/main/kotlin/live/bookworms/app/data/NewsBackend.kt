package live.bookworms.app.data

import live.bookworms.rules.AppVersions
import live.bookworms.rules.NewsRelease

/** What came out for Android, and when you [joinedAt], if that's known. */
data class WhatsNew(val releases: List<NewsRelease> = emptyList(), val joinedAt: String? = null)

/** What's new in the app, by the rules of [BookBackend]. */
interface NewsBackend {
    suspend fun news(): WhatsNew

    /** Null while the website has nothing to say about Android. */
    suspend fun newestApp(): AppVersions.Latest?
}
