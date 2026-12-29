package live.bookworms.rules

import kotlin.math.roundToInt

/**
 * What a player's picture fills in on the log sheet, and the [note] that says so
 * (LogProgressSheet.readScreenshot on the iPhone). Null is left as it was. Nothing is filled in
 * without a [mode].
 */
data class PlayerFill(
    val note: String,
    val mode: LogMode? = null,
    val time: String? = null,
    val length: String? = null,
    val chapterIndex: Int? = null,
    val chapterTime: String? = null,
    val chapterTimeIsLeft: Boolean = false,
    val chapterLength: String? = null,
) {
    companion object {
        /** [lengthTyped] is what the sheet says the audiobook's length is, [audioSeconds] what its chapters say. */
        fun of(reading: PlayerReading, lengthTyped: String, audioSeconds: Int?): PlayerFill {
            val note = "Read ${parts(reading).joinToString(" · ")}. Check it, then save."
            val length = Durations.parse(lengthTyped) ?: audioSeconds
            // Players show it at the speed that's playing, and the sheet wants the book's own time.
            val left = reading.bookLeft?.let { Durations.hourMinute((it * (reading.speed ?: 1.0)).roundToInt()) }
            val elapsed = reading.chapterElapsed
            val chapterLeft = reading.chapterLeft
            return when {
                // The book's time left is exact when its length is known.
                left != null && length != null -> PlayerFill(note, LogMode.TimeLeft, time = left, length = if (lengthTyped.isEmpty()) Durations.hourMinute(length) else null)
                // Without one the chapter, and how far into it, place it just as well.
                reading.chapterIndex != null -> PlayerFill(
                    note, LogMode.Chapter, chapterIndex = reading.chapterIndex,
                    chapterTime = (elapsed ?: chapterLeft)?.let(Durations::clock), chapterTimeIsLeft = elapsed == null && chapterLeft != null,
                    chapterLength = if (elapsed != null && chapterLeft != null) Durations.clock(elapsed + chapterLeft) else null,
                )
                left != null -> PlayerFill("$note Add the audiobook's length to finish (it's on the book's page in Audible).", LogMode.TimeLeft, time = left)
                reading.chapterTitle != null -> PlayerFill(
                    "Found \"${reading.chapterTitle}\" but not the book's time left. Show the whole title's time left in Audible's player settings, or add this book's chapters on its page.",
                )
                else -> PlayerFill("Couldn't find the chapter or time left. Screenshot the full player screen.")
            }
        }

        private fun parts(reading: PlayerReading) = listOfNotNull(
            reading.chapterTitle,
            reading.chapterElapsed?.let { "${Durations.clock(it)} in" },
            reading.bookLeft?.let { "${Durations.words(it)} left${at(reading.speed ?: 1.0)}" },
        )

        private fun at(speed: Double) = if (speed == 1.0) "" else " at ${speed.toString().removeSuffix(".0")}×"
    }
}
