package live.bookworms.rules

/** The words under a day's goal (src/domain/rings.ts). */
object Rings {
    /** "8 more pages to go today." */
    fun toGo(value: Int, target: Int, closed: Boolean, unit: String): String {
        if (closed) return "Today's goal is done."
        return "${Words.formatCount(target - value)} more ${(if (unit == "minutes") "minute" else "page") + if (target - value == 1) "" else "s"} to go today."
    }
}
