package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** What a friend is up to, and who stands first, as the website says it. */
class FriendsTest {
    private val now: Instant = Instant.parse("2026-12-31T12:00:00Z")

    @Serializable
    private data class Told(val reading: Open? = null, val latest: Place? = null, val activeAt: String? = null) {
        @Serializable
        data class Open(val title: String, val startedAt: String, val loggedAt: String? = null)

        @Serializable
        data class Place(val title: String, val percent: Double, val at: String)

        fun status() = FriendStatus(
            reading?.let { FriendStatus.Reading(book(it.title), Instant.parse(it.startedAt), it.loggedAt?.let(Instant::parse)) },
            latest?.let { FriendStatus.Latest(book(it.title), it.percent, Instant.parse(it.at)) },
            activeAt?.let(Instant::parse),
        )
    }

    @Test fun `says what they're on like the website`() = replay<Told, String?>("friend-line") { Friends.line(it.status(), now) }

    @Test fun `says it under their face like the website`() = replay<Told, String?>("friend-chip") { Friends.caption(it.status(), now) }

    @Serializable
    private data class Somebody(val id: String, val username: String, @SerialName("display_name") val name: String) {
        fun person() = Person(id, username, name)
    }

    @Serializable
    private data class Crowd(val friends: List<Somebody>, val reading: List<Reads>, val activity: List<Logged>, val active: List<Active>) {
        @Serializable
        data class Reads(val userId: String, val title: String, val startedAt: String, val loggedAt: String? = null)

        @Serializable
        data class Logged(val userId: String, val title: String, val percent: Double, val at: String)

        @Serializable
        data class Active(val userId: String, val at: String)
    }

    @Serializable
    private data class Stands(val id: String, val reading: String?, val latest: String?, val seen: Long?)

    @Test fun `stands them in the website's order`() = replay<Crowd, List<Stands>>("friend-order") { crowd ->
        val statuses = Friends.statuses(
            crowd.reading.map { it.userId to FriendStatus.Reading(book(it.title), Instant.parse(it.startedAt), it.loggedAt?.let(Instant::parse)) },
            crowd.activity.map { it.userId to FriendStatus.Latest(book(it.title), it.percent, Instant.parse(it.at)) },
            crowd.active.map { it.userId to Instant.parse(it.at) },
        )
        Friends.order(crowd.friends.map { it.person() }, statuses).map {
            val status = statuses[it.id] ?: FriendStatus()
            Stands(it.id, status.reading?.book?.title, status.latest?.book?.title, status.seenAt?.toEpochMilli())
        }
    }

    @Serializable
    private data class Asked(val friends: List<Somebody>, val query: String)

    @Test fun `finds the friends the website finds`() = replay<Asked, List<String>>("friend-match") { Friends.match(it.friends.map(Somebody::person), it.query).map(Person::id) }

    @Serializable
    private data class Beat(val updatedAt: String, val via: String)

    @Test fun `stops saying somebody reads when the website does`() = replay<Beat, Boolean>("friend-now") { Friends.isReadingNow(Instant.parse(it.updatedAt), it.via == "log", now) }

    @Test fun `what somebody last had open is the book beside them`() {
        val reading = FriendStatus.Reading(book("Emma"), now)
        val latest = FriendStatus.Latest(book("Dracula"), 40.0, now)
        assertEquals("Emma", FriendStatus(reading, latest).book?.title)
        assertEquals("Dracula", FriendStatus(latest = latest).book?.title)
        assertNull(FriendStatus(activeAt = now).book)
    }

    private companion object {
        fun book(title: String) = FriendBook(title, title)
    }
}
