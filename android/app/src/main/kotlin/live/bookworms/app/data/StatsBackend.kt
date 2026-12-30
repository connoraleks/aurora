package live.bookworms.app.data

import java.time.ZoneId

/** Your streaks, your weeks and what you read on any day. Days are those of the zone. */
interface StatsBackend {
    /** Your numbers, and when you'll finish what you're reading. */
    suspend fun stats(zone: ZoneId): ReadingStats

    /** A [month] (YYYY-MM) of your log. Without one it's this month. */
    suspend fun history(month: String?, zone: ZoneId): ReadingHistory

    /** Marks a day you missed as read. A refusal has the database's word for it as its message (StreakFix.error). */
    suspend fun fixDay(day: String, zone: ZoneId)
    suspend fun unfixDay(day: String)
}
