package live.bookworms.rules

import kotlin.math.floor

/**
 * What friends read, as a feed (src/domain/friend-feed.ts): one line for each friend, book and day
 * rather than one for each log. A day ends at midnight where the person looking is. Everything comes
 * in newest first, and a row without its person or its book is one you may not see.
 */
object Activity {
    data class Log(val percent: Double, val at: String, val userId: String?, val bookId: String?)

    /** The day's last log by its place in the list, and how far they came since the last day before it that's known. */
    data class Kept(val index: Int, val gain: Double?)

    fun collapse(logs: List<Log>, zone: String, limit: Int = LIMIT): List<Kept> {
        val days = logs.map { Days.dayKey(it.at, zone) }
        val kept = mutableListOf<Kept>()
        val seen = HashSet<Triple<String, String, String>>()
        for ((at, log) in logs.withIndex()) {
            if (kept.size == limit) break
            if (!seen.add(Triple(log.userId ?: continue, log.bookId ?: continue, days[at]))) continue
            val before = (at + 1..logs.lastIndex).firstOrNull { logs[it].userId == log.userId && logs[it].bookId == log.bookId && days[it] != days[at] }?.let { logs[it].percent }
            val gain = before?.let { log.percent - it }
            // A day that only went back says nothing, unless they finished.
            if (gain != null && gain < 1 && !(log.percent >= 100 && before < 100)) continue
            kept += Kept(at, gain)
        }
        return kept
    }

    /** "+10%", when it adds something. */
    fun gain(gain: Double?, percent: Double): String? = gain?.takeIf { percent < 100 }?.let { floor(it).toInt() }?.takeIf { it >= 1 }?.let { "+$it%" }

    data class Save(val at: String, val userId: String?, val bookId: String?)

    /** The day's last one by its place in the list, and how many there were. */
    data class Saves(val index: Int, val count: Int)

    fun quotes(saves: List<Save>, zone: String, limit: Int = LIMIT): List<Saves> {
        val days = LinkedHashMap<Triple<String, String, String>, Saves>()
        for ((at, save) in saves.withIndex()) {
            val day = Triple(save.userId ?: continue, save.bookId ?: continue, Days.dayKey(save.at, zone))
            val line = days[day]
            if (line != null) days[day] = line.copy(count = line.count + 1) else if (days.size < limit) days[day] = Saves(at, 1)
        }
        return days.values.toList()
    }

    /** Between their name and the book's title. */
    fun quoteVerb(count: Int): String = if (count == 1) "saved a quote from" else "saved $count quotes from"

    /** The [logs] by their places, but for finishes that show as a card of their own ([cards], by person and book). */
    fun withoutCards(logs: List<Log>, cards: Set<Pair<String, String>>): List<Int> =
        logs.indices.filter { at -> logs[at].let { it.percent < 100 || it.userId == null || it.bookId == null || (it.userId to it.bookId) !in cards } }

    private const val LIMIT = 20
}
