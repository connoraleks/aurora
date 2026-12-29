package live.bookworms.rules

import java.time.Duration
import java.time.Instant

/** The minutes a timed sitting fills in, and what the log sheet says about them. */
data class TimerFill(val minutes: Int?, val note: String)

/**
 * The reading timer's math and words (src/domain/reading-timer.ts). One timer for each reader,
 * kept on the account, so it runs on every device at once.
 */
object ReadingTimer {
    /** A log holds at most a day of minutes (the database checks the same). */
    const val MAX_MINUTES = 1440

    /** Longer than this in one sitting and the timer was probably left running. */
    const val LONG_MINUTES = 240

    object Words {
        const val START = "Start timer"
        const val PAUSE = "Pause"
        const val RESUME = "Resume"
        const val STOP = "Stop and log"
        const val DISCARD = "Discard"
        const val PAUSED = "Paused"
        const val TIME_READ = "Time read"
    }

    /** Seconds timed so far: from the start to now (or to the pause), less the time paused. */
    fun elapsed(startedAt: Instant, pausedAt: Instant?, pausedSeconds: Int, now: Instant): Int =
        (Duration.between(startedAt, pausedAt ?: now).seconds - pausedSeconds).coerceIn(0, Int.MAX_VALUE.toLong()).toInt()

    /** The minutes a sitting adds to its log: the nearest minute, at most a day, and none under half a minute. */
    fun minutes(seconds: Int): Int? = Math.round(seconds / 60.0).toInt().takeIf { it >= 1 }?.coerceAtMost(MAX_MINUTES)

    /** What the log sheet fills in. A timer left running fills in nothing, so it never adds hours nobody read. */
    fun logFill(minutes: Int?): TimerFill {
        if (minutes == null || minutes <= LONG_MINUTES) {
            return TimerFill(minutes, "Saving ends the timer. Change the time if you stepped away.")
        }
        val ran = if (minutes >= MAX_MINUTES) "a day or more" else minutesText(minutes)
        return TimerFill(
            minutes = null,
            note = "Your timer ran for $ran, so it may have been left on. Enter the minutes you read, or leave it empty. Saving ends the timer.",
        )
    }

    /** The running clock: "4:07", "12:30", "1:02:03". */
    fun clock(seconds: Int): String = Durations.clock(seconds)

    /** A log's time: "25 min", "1 hr 5 min". */
    fun minutesText(minutes: Int): String {
        val m = minutes.coerceAtLeast(0)
        return when {
            m < 60 -> "$m min"
            m % 60 == 0 -> "${m / 60} hr"
            else -> "${m / 60} hr ${m % 60} min"
        }
    }
}
