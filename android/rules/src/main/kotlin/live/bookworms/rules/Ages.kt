package live.bookworms.rules

import java.time.Duration
import java.time.Instant

/** How long ago something was, for a list (src/domain/notifications.ts). [at] is a moment as the database writes it. */
object Ages {
    /** "now", "5m", "2h", "3d", "4w" */
    fun short(at: String, now: Instant): String = aged(at, now) { n, unit -> "$n${unit.first()}" }

    /** The same in words: "now", "5 minutes ago" */
    fun spoken(at: String, now: Instant): String = aged(at, now) { n, unit -> "${Words.counted(n.toInt(), unit)} ago" }

    private fun aged(at: String, now: Instant, say: (Long, String) -> String): String {
        val ago = MeetingTimes.moment(at)?.let { Duration.between(it, now) } ?: return "now"
        return when {
            ago.toMinutes() < 1 -> "now"
            ago.toHours() < 1 -> say(ago.toMinutes(), "minute")
            ago.toDays() < 1 -> say(ago.toHours(), "hour")
            ago.toDays() < 7 -> say(ago.toDays(), "day")
            else -> say(ago.toDays() / 7, "week")
        }
    }
}
