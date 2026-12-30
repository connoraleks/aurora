package live.bookworms.rules

import kotlinx.serialization.Serializable

/** A goal to read every book on one of your shelves, by a day or whenever you get there. */
@Serializable
data class ShelfGoal(val shelfId: String, /** YYYY-MM-DD */ val finishBy: String? = null)

/** Reading what's on a shelf (src/domain/shelf-goals.ts). */
object ShelfGoals {
    data class Count(val finished: Int, val total: Int) {
        val done: Boolean get() = total in 1..finished
    }

    fun count(statuses: List<String>): Count = Count(statuses.count { it == "finished" }, statuses.size)

    /** "2 of 5 finished, by March 20" */
    fun line(count: Count, finishBy: String?, today: String): String {
        val (finished, total) = count
        if (total == 0) return "Nothing on this shelf yet"
        if (count.done) return if (total == 1) "Finished" else "All $total finished"
        val words = "$finished of $total finished"
        val day = FinishPlans.date(finishBy ?: return words, today)
        return if (finishBy < today) "$words. $day has passed." else "$words, by $day"
    }

    /** "One every 4 weeks gets you there". Null without a day ahead, or with nothing left. */
    fun pace(count: Count, finishBy: String?, today: String): String? {
        val left = count.total - count.finished
        if (left <= 0 || finishBy == null || finishBy < today) return null
        if (left == 1) return "One to go"
        val days = Days.daysBetween(today, finishBy) + 1
        // Rounded down, so keeping to it always gets you there in time.
        val each = days / left
        if (each < 1) return "${(left + days - 1) / days} a day gets you there"
        val every = if (each == 1) "a day" else if (each < 14) "every $each days" else "every ${each / 7} weeks"
        return "One $every gets you there"
    }

    /** The covers' order: finished ones first, then what you're reading, then the shelf's own. */
    fun <T> order(books: List<T>, status: (T) -> String): List<T> = books.sortedBy { listOf("finished", "reading").indexOf(status(it)).let { at -> if (at < 0) 2 else at } }
}
