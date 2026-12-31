package live.bookworms.rules

import java.time.DateTimeException
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** When a club meets, in words (src/domain/meetings.ts). */
object MeetingTimes {
    private val plain = DateTimeFormatter.ofPattern("EEE, MMM d, h:mm a", Locale.US)
    private val named = DateTimeFormatter.ofPattern("EEE, MMM d, h:mm a zzz", Locale.US)

    /** "Mon, Jan 4, 7:30 PM", [at] a moment as the database writes it. A zone this phone doesn't know reads as UTC, and says so. */
    fun text(at: String, zone: String, withZone: Boolean = false): String {
        val moment = try {
            OffsetDateTime.parse(at)
        } catch (_: DateTimeException) {
            return "Time to be confirmed"
        }
        val there = try {
            ZoneId.of(zone)
        } catch (_: DateTimeException) {
            null
        }
        // The line may break after each comma, but not within the day or the time.
        return (if (withZone || there == null) named else plain).format(moment.atZoneSameInstant(there ?: ZoneId.of("UTC"))).split(", ").joinToString(", ") { it.replace(' ', '\u00A0') }
    }
}
