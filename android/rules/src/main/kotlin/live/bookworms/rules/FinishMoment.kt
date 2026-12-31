package live.bookworms.rules

import kotlin.math.abs

/** One piece of confetti. [left] is in percent of the width, and [tone] is its color, 0 to 3. */
data class ConfettiPiece(
    val left: Double,
    val delayMs: Int,
    val durationMs: Int,
    /** Sideways over the fall, either way. */
    val drift: Int,
    /** Turned over the fall, in degrees. */
    val turn: Int,
    val size: Int,
    val tone: Int,
)

/** What plays when you finish a book today (src/domain/finish-moment.ts). [key] is the account's word for it. */
enum class FinishMoment(override val key: String, val ms: Int, override val label: String, val hint: String) : AccountChoice {
    Stamp("stamp", 2200, "A quiet stamp", "A Finished stamp with the date presses onto the page for a moment."),
    Confetti("confetti", 3000, "Confetti", "The Finished stamp, with confetti falling behind it."),
    None("none", 0, "Nothing", "The book moves to Read, and that's all."),
    ;

    /**
     * Whether it plays for a change to a copy on screen: it wasn't finished, now it is, today. A
     * day either side counts as today, because the database dates a finish in UTC.
     */
    fun plays(was: String?, now: String?, finishedOn: String?, today: String, issue: Boolean): Boolean {
        if (this == None || issue || was == null || was == FINISHED || now != FINISHED || finishedOn == null) return false
        return abs(Days.daysBetween(finishedOn, today)) <= 1
    }

    companion object {
        private const val FINISHED = "finished"
        const val CONFETTI_COUNT = 36
        private val MONTHS = listOf("JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC")
        private val DAY = Regex("""(\d{4})-(\d{2})-(\d{2})""")

        /** The account's choice, or the stamp when there's none or one this version doesn't know. */
        fun of(key: String?): FinishMoment = entries.firstOrNull { it.key == key } ?: Stamp

        /** The date on the stamp: "DEC 17, 2026". "" for anything that isn't a day. */
        fun stampDate(day: String): String {
            val (year, month, date) = DAY.matchEntire(day)?.destructured ?: return ""
            val name = MONTHS.getOrNull(month.toInt() - 1) ?: return ""
            return if (date.toInt() in 1..31) "$name ${date.toInt()}, $year" else ""
        }

        /** The same shower every time, and the same one as on the website and the iPhone. */
        fun confetti(count: Int = CONFETTI_COUNT): List<ConfettiPiece> {
            var seed = 20261217L
            fun next(): Double {
                seed = seed * 48271 % 2147483647
                return seed / 2147483647.0
            }
            return List(count) { i ->
                ConfettiPiece(
                    left = Math.round((i + next()) / count * 1000) / 10.0,
                    delayMs = Math.round(next() * 500).toInt(),
                    durationMs = 1600 + Math.round(next() * 800).toInt(),
                    drift = Math.round((next() - 0.5) * 160).toInt(),
                    turn = Math.round((next() - 0.5) * 1080).toInt(),
                    size = 6 + Math.round(next() * 4).toInt(),
                    tone = i % 4,
                )
            }
        }
    }
}
