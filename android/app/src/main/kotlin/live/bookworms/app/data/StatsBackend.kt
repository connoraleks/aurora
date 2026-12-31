package live.bookworms.app.data

import java.time.ZoneId
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.QuickRead
import live.bookworms.rules.ReaderNumbers

/** Your streaks, your weeks and what you read on any day. Days are those of the zone. */
interface StatsBackend {
    /** Your numbers, and when you'll finish what you're reading. */
    suspend fun stats(zone: ZoneId): ReadingStats

    /** A [month] (YYYY-MM) of your log. Without one it's this month. */
    suspend fun history(month: String?, zone: ZoneId): ReadingHistory

    /** Marks a day you missed as read. A refusal has the database's word for it as its message (StreakFix.error). */
    suspend fun fixDay(day: String, zone: ZoneId)
    suspend fun unfixDay(day: String)

    /** What you finished, counted, for a year or "all". Without a [scope] it's this year when something was finished in it. With a [reader] it's theirs, which fails when you may not see them. */
    suspend fun numbers(scope: String?, zone: ZoneId, reader: String? = null): ReaderNumbers

    /** The few lines of those numbers for Stats, or null before you finish a book. */
    suspend fun numbersTeaser(zone: ZoneId, reader: String? = null): NumbersTeaser?

    /** Your pages an hour for each book, latest first, or for one. */
    suspend fun readingSpeeds(bookId: String? = null): List<BookSpeed>

    /** Your quickest finished books, by pages a day. */
    suspend fun quickestReads(): List<QuickRead>
}
