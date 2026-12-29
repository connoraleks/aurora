package live.bookworms.rules

/**
 * Times in an audiobook, read and written as on the website (src/domain/progress.ts) and the
 * iPhone app (LogProgressSheet). "6:12" is hours and minutes for a whole book, because books run
 * for hours, and "14:03" is minutes and seconds inside a chapter, as players show it.
 */
object Durations {
    private val HOURS_MINUTES = Regex("""(?:(\d+)\s*h)?\s*(?:(\d+)\s*m)?""")

    /** The whole book's time in seconds: "1:02:03", "4:30" (h:mm), "3h 20m", "3h" or "45m". */
    fun parse(text: String): Int? {
        val typed = text.typed().lowercase()
        HOURS_MINUTES.matchEntire(typed)?.destructured?.let { (hours, minutes) ->
            if (hours.isNotEmpty() || minutes.isNotEmpty()) return seconds(hours.ifEmpty { "0" }, minutes.ifEmpty { "0" }, "0")
        }
        val parts = clockParts(typed) ?: return null
        return seconds(parts[0], parts[1], parts.getOrElse(2) { "0" })
    }

    /** A time inside a chapter in seconds: "14:03" (m:ss) or "1:02:41". Players write what's left as "-1:02:41". */
    fun parseChapterClock(text: String): Int? {
        val parts = clockParts(text.typed().removePrefix("-").trim()) ?: return null
        return if (parts.size == 2) seconds("0", parts[0], parts[1]) else seconds(parts[0], parts[1], parts[2])
    }

    /** Two or three numbers with colons between, all but the first under 60. */
    private fun clockParts(typed: String): List<String>? = typed.split(":").takeIf { parts ->
        parts.size in 2..3 &&
            parts.all { part -> part.isNotEmpty() && part.all { it in '0'..'9' } } &&
            parts.drop(1).all { (it.toIntOrNull() ?: 60) < 60 }
    }

    private fun seconds(hours: String, minutes: String, seconds: String): Int? {
        val h = hours.toIntOrNull() ?: return null
        val m = minutes.toIntOrNull() ?: return null
        val s = seconds.toIntOrNull() ?: return null
        return (h * 3600L + m * 60L + s).takeIf { it <= Int.MAX_VALUE }?.toInt()
    }

    /** "3h 20m", or "45m" under an hour. */
    fun words(seconds: Int): String {
        val s = seconds.coerceAtLeast(0)
        return if (s >= 3600) "${s / 3600}h ${s % 3600 / 60}m" else "${s / 60}m"
    }

    /** "14:03", or "1:02:41" from an hour. */
    fun clock(seconds: Int): String {
        val s = seconds.coerceAtLeast(0)
        val tail = two(s % 60)
        return if (s >= 3600) "${s / 3600}:${two(s % 3600 / 60)}:$tail" else "${s / 60}:$tail"
    }

    /** "6:12", hours and minutes, for a field that holds the whole book's time. */
    fun hourMinute(seconds: Int): String {
        val s = seconds.coerceAtLeast(0)
        return "${s / 3600}:${two(s % 3600 / 60)}"
    }

    private fun two(number: Int) = number.toString().padStart(2, '0')
}
