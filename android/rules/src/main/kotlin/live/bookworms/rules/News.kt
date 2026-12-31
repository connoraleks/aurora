package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.Serializable

/** One thing that's new. [icon] and where its [action] leads are the website's own words for them. */
@Serializable
data class NewsItem(val title: String, val how: String, val icon: String = "star", val action: NewsAction? = null, val headline: Boolean = false)

@Serializable
data class NewsAction(val label: String, val to: String)

/** What came out together. A later one's [id] sorts after an earlier one's. */
@Serializable
data class NewsRelease(val id: String, val liveAt: String, val items: List<NewsItem>)

/** All that's new since somebody last looked, under the day of the newest. */
data class NewsUpdate(val id: String, val label: String, val items: List<NewsItem>)

/** What came out on one day. */
data class NewsDay(val id: String, val label: String, val items: List<NewsItem>)

/** "What's new" (src/domain/whats-new.ts). */
object News {
    /** How long an update is still worth telling. The list always has it. */
    private val WORTH = Duration.ofDays(45)

    /** How many highlights are listed before "Show N more". */
    private const val AT_FIRST = 6

    private val NewsRelease.live: Instant? get() = runCatching { Days.instant(liveAt) }.getOrNull()

    /** What this app has of them, the newest first. It was [builtAt] then, or has everything when that's null. */
    fun inBuild(releases: List<NewsRelease>, builtAt: Instant?, now: Instant): List<NewsRelease> {
        val last = if (builtAt == null) now else minOf(builtAt, now)
        return releases.filter { release -> release.live?.let { it <= last } == true }.sortedByDescending { it.id }
    }

    /** Those to tell about: newer than the last one seen here, from after the person joined, and not too long ago. */
    fun toShow(releases: List<NewsRelease>, seenId: String?, joinedAt: String?, builtAt: Instant?, now: Instant): List<NewsRelease> {
        val joined = joinedAt?.let { runCatching { Days.instant(it) }.getOrNull() }
        return inBuild(releases, builtAt, now).filter { release ->
            val live = release.live!!
            (seenId == null || release.id > seenId) && live >= now - WORTH && (joined == null || live > joined)
        }
    }

    /** One or two more than the usual number are simply listed, so nobody taps "Show 1 more". */
    fun first(total: Int): Int = if (total <= AT_FIRST + 2) total else AT_FIRST

    /** As they come when all are listed. When most wait, the headlines lead. */
    fun order(items: List<NewsItem>): List<NewsItem> = if (first(items.size) == items.size) items else items.sortedByDescending { it.headline }

    /** "December 12, 2026", the same everywhere. */
    fun label(liveAt: String): String = Days.text(Days.instant(liveAt).toString(), "MMMM d, yyyy")

    /** Null when nothing is new. */
    fun update(releases: List<NewsRelease>): NewsUpdate? = releases.firstOrNull()?.let { newest -> NewsUpdate(newest.id, label(newest.liveAt), order(releases.flatMap { it.items }.distinct())) }

    /** Several can come out on a day, which is listed once. */
    fun byDay(releases: List<NewsRelease>): List<NewsDay> =
        releases.groupBy { label(it.liveAt) }.map { (label, day) -> NewsDay(day.first().id, label, day.flatMap { it.items }) }
}
