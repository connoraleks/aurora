package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.QuickRead
import live.bookworms.rules.ReaderNumbers

/** Your numbers and your history, worked out by the website, and the days you mark as read. */
internal class SupabaseStats(private val door: SupabaseDoor, private val website: Website) : StatsBackend {
    override suspend fun stats(zone: ZoneId): ReadingStats = door.asked { door.json.decodeFromJsonElement(website.get("stats", "tz" to zone.id)) }

    override suspend fun history(month: String?, zone: ZoneId): ReadingHistory = door.asked {
        door.json.decodeFromJsonElement(website.get("history", *listOfNotNull("tz" to zone.id, month?.let { "month" to it }).toTypedArray()))
    }

    override suspend fun fixDay(day: String, zone: ZoneId) = door.signedIn {
        door.call("fix_streak_day", "p_day" to JsonPrimitive(day), "p_tz" to JsonPrimitive(zone.id))
        Unit
    }

    override suspend fun unfixDay(day: String) = door.signedIn {
        door.call("unfix_streak_day", "p_day" to JsonPrimitive(day))
        Unit
    }

    override suspend fun numbers(scope: String?, zone: ZoneId, reader: String?): ReaderNumbers = door.asked {
        door.json.decodeFromJsonElement(website.get("numbers", *listOfNotNull("tz" to zone.id, scope?.let { "scope" to it }, reader?.let { "reader" to it }).toTypedArray()))
    }

    override suspend fun numbersTeaser(zone: ZoneId, reader: String?): NumbersTeaser? = door.asked {
        door.json.decodeFromJsonElement<Card>(website.get("numbers", *listOfNotNull("tz" to zone.id, "part" to "teaser", reader?.let { "reader" to it }).toTypedArray())).teaser
    }

    @Serializable
    private data class Card(val teaser: NumbersTeaser? = null)

    override suspend fun readingSpeeds(bookId: String?): List<BookSpeed> = door.asked {
        door.readable(door.rows(door.call("my_reading_speeds", *listOfNotNull(bookId?.let { "p_book" to JsonPrimitive(it) }).toTypedArray())))
    }

    override suspend fun quickestReads(): List<QuickRead> = door.asked { door.readable(door.rows(door.call("my_quickest_reads"))) }
}
