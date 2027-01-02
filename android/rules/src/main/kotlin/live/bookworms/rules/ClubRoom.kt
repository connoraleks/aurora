package live.bookworms.rules

import java.time.ZoneId
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive

/** How many books somebody finished. */
@Serializable
data class MemberReading(val thisYear: Int, val allTime: Int)

/** A book several members finished, with who they are. */
@Serializable
data class SharedBook(val book: SpaceBook, val readers: List<String>)

@Serializable
data class RoomStat(val value: String, val label: String)

/** What a club has read together, as far as you may see it (src/domain/club-room.ts). [members] has only those whose reading you may see. */
@Serializable
data class ClubRoom(val since: String, val founder: String? = null, val booksRead: Int = 0, val members: Map<String, MemberReading> = emptyMap(), val sharedCount: Int = 0, /** Most readers first. */ val shared: List<SharedBook> = emptyList()) {
    /** "3 club books done", "124 books read", "21 in common", "17 days together". A number that's still 0 waits. [before], for a club that read together before it came here, takes the days' place. */
    fun stats(clubBooks: Int, today: String, zone: ZoneId, before: RoomStat? = null): List<RoomStat> {
        val days = Days.daysBetween(Days.dayKey(since, zone.id), today).coerceAtLeast(1)
        fun stat(count: Int, one: String, many: String) = RoomStat(Words.formatCount(count), if (count == 1) one else many)
        return listOfNotNull(
            stat(clubBooks, "club book done", "club books done").takeIf { clubBooks > 0 }, stat(booksRead, "book read", "books read").takeIf { booksRead > 0 },
            stat(sharedCount, "in common", "in common").takeIf { sharedCount > 0 }, before ?: stat(days, "day together", "days together"),
        )
    }

    companion object {
        /** Members listed on the club's page. The rest are on its People page. */
        const val MEMBER_ROWS = 12

        /** From what club_room() answers, which is nothing for somebody who isn't in the club. */
        fun of(stored: JsonElement?): ClubRoom? {
            val room = stored.parts ?: return null
            val shared = room["shared"].items.mapNotNull { row ->
                SpaceBook.of(row)?.let { book -> SharedBook(book, row.parts?.get("readers").items.mapNotNull { it.text }) }?.takeIf { it.readers.size > 1 }
            }
            return ClubRoom(
                room["since"].text ?: return null, room["founder"].text, room["books_read"].count(),
                room["members"].items.mapNotNull { row -> row.parts?.let { member -> member["id"].text?.let { it to MemberReading(member["this_year"].count(), member["all_time"].count()) } } }.toMap(),
                maxOf(shared.size, room["shared_count"].count()), shared,
            )
        }

        private fun JsonElement?.count(): Int = (this as? JsonPrimitive)?.content?.toDoubleOrNull()?.takeIf(Double::isFinite)?.toInt()?.coerceAtLeast(0) ?: 0

        /** The line under a member's name: where they are in the club's [book], else what they read, else since when they're here. */
        fun memberLine(book: String?, place: ClubPlace?, reading: MemberReading?, joinedAt: String): String = when {
            book != null && place?.finished == true -> "Finished $book"
            book != null && place != null && place.percent > 0 -> "At ${Percent.text(place.percent)}"
            reading != null && reading.thisYear > 0 -> "${Words.counted(reading.thisYear, "book")} this year"
            reading != null && reading.allTime > 0 -> "${Words.counted(reading.allTime, "book")} read"
            else -> "Joined ${Days.text(joinedAt, "MMMM yyyy")}"
        }

        /** One each: a title they hold, else what they are to the club. */
        fun memberBadge(userId: String, role: ClubRole, founder: String?, titles: Superlatives?): String? = titles?.of(userId) ?: if (userId == founder) "Founder" else role.label
    }
}
