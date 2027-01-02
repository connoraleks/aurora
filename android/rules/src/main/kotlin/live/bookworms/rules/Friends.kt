package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** Somebody on Book Worms, as everyone who may find them sees them. */
@Serializable
data class Person(val id: String, val username: String, @SerialName("display_name") val displayName: String, @SerialName("avatar_url") val avatarUrl: String? = null) {
    companion object {
        fun of(stored: JsonElement?): Person? = stored.parts?.let { one ->
            val username = one["username"].text ?: return null
            Person(one["id"].text ?: return null, username, one["display_name"].filled ?: username, one["avatar_url"].filled)
        }
    }
}

/** A book as it stands beside a friend. */
@Serializable
data class FriendBook(val id: String, val title: String, val author: String? = null, val coverUrl: String? = null)

/** What a friend is up to, as far as they let you know. */
data class FriendStatus(
    val reading: Reading? = null,
    /** Their newest progress. */
    val latest: Latest? = null,
    /** When they last had the app or the website open. */
    val activeAt: Instant? = null,
) {
    /** A book that's open right now, or one they logged in the last few minutes, which [loggedAt] says. */
    data class Reading(val book: FriendBook, val startedAt: Instant, val loggedAt: Instant? = null)

    data class Latest(val book: FriendBook, val percent: Double, val at: Instant)

    /** The one beside their name. */
    val book: FriendBook? get() = reading?.book ?: latest?.book

    /** When they were last around. */
    val seenAt: Instant? get() = listOfNotNull(latest?.at, activeAt).maxOrNull()
}

/** Friends: what they're up to and who stands first (src/domain/friend-status.ts, social.ts). */
object Friends {
    private val READER_FRESH = Duration.ofMinutes(5)
    private val LOG_FRESH = Duration.ofMinutes(15)

    /** The other phone's clock may be a little ahead. */
    private val AHEAD = Duration.ofSeconds(60)

    /** Whether they still read, by when that was last said: by an open book, or [fromLog] by their progress. */
    fun isReadingNow(updatedAt: Instant, fromLog: Boolean, now: Instant): Boolean {
        val age = Duration.between(updatedAt, now)
        return age >= AHEAD.negated() && age <= if (fromLog) LOG_FRESH else READER_FRESH
    }

    /** One for each friend there's something to say about: the newest of each. */
    fun statuses(reading: List<Pair<String, FriendStatus.Reading>>, activity: List<Pair<String, FriendStatus.Latest>>, active: List<Pair<String, Instant>>): Map<String, FriendStatus> {
        val open = reading.newest { it.startedAt }
        val latest = activity.newest { it.at }
        val seen = active.newest { it }
        return (open.keys + latest.keys + seen.keys).associateWith { FriendStatus(open[it], latest[it], seen[it]) }
    }

    private fun <T : Any> List<Pair<String, T>>.newest(at: (T) -> Instant): Map<String, T> = groupBy({ it.first }, { it.second }).mapValues { (_, all) -> all.maxBy(at) }

    /** "now", "12m", "2h", "3d", "5w", "1y". */
    private fun ago(at: Instant, now: Instant): String {
        val gone = Duration.between(at, now).coerceAtLeast(Duration.ZERO)
        val days = gone.toDays()
        return when {
            gone.toMinutes() < 1 -> "now"
            gone.toHours() < 1 -> "${gone.toMinutes()}m"
            days < 1 -> "${gone.toHours()}h"
            days < 7 -> "${days}d"
            days < 365 -> "${days / 7}w"
            else -> "${days / 365}y"
        }
    }

    /** How long a book has been open: "18 min", "1 h 5 min". To the nearest minute. */
    fun readingTime(startedAt: Instant, now: Instant): String {
        val minutes = Math.floorDiv(Duration.between(startedAt, now).toMillis() + 30_000, 60_000L)
        return when {
            minutes < 1 -> "just started"
            minutes < 60 -> "$minutes min"
            minutes % 60 == 0L -> "${minutes / 60} h"
            else -> "${minutes / 60} h ${minutes % 60} min"
        }
    }

    private fun caption(reading: FriendStatus.Reading, now: Instant): String {
        val minutes = Duration.between(reading.loggedAt ?: return readingTime(reading.startedAt, now), now).toMinutes()
        return if (minutes < 1) "just now" else "${minutes}m ago"
    }

    /** Under their face: "18 min" while they read, else "2h ago". */
    fun caption(status: FriendStatus, now: Instant): String? {
        status.reading?.let { return caption(it, now) }
        val ago = ago(status.seenAt ?: return null, now)
        return if (ago == "now") "just now" else "$ago ago"
    }

    /** In the list: "The Salt Road · 18 min", "62% through The Salt Road · 2h", "Active 3h ago". Null when there's nothing to say. */
    fun line(status: FriendStatus, now: Instant): String? {
        status.reading?.let { return "${it.book.title} · ${caption(it, now)}" }
        val latest = status.latest ?: return status.activeAt?.let { at -> ago(at, now).let { if (it == "now") "Active just now" else "Active $it ago" } }
        val ago = ago(latest.at, now)
        return if (latest.percent >= 100) "Finished ${latest.book.title} · $ago" else "${Percent.text(latest.percent)} through ${latest.book.title} · $ago"
    }

    /** Who reads now, whoever opened a book last first; then who was around last; then the others by name. */
    fun order(friends: List<Person>, statuses: Map<String, FriendStatus>): List<Person> = friends.sortedByText(
        compareBy<Person> { person -> statuses[person.id].let { if (it?.reading != null) 0 else if (it?.seenAt != null) 1 else 2 } }
            .thenByDescending { person -> statuses[person.id]?.let { it.reading?.startedAt ?: it.seenAt } },
    ) { it.displayName }

    /** Those whose name has what was typed, or whose username starts with it. Under two letters nobody. */
    fun match(friends: List<Person>, query: String): List<Person> {
        val typed = query.trim().lowercase().removePrefix("@")
        if (typed.length < 2) return emptyList()
        val username = typed.replace(' ', '_')
        return friends.filter { typed in it.displayName.lowercase() || it.username.lowercase().startsWith(username) }
    }
}
