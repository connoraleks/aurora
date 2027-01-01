package live.bookworms.rules

import java.time.DateTimeException
import java.time.Instant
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
        val moment = moment(at) ?: return "Time to be confirmed"
        val there = known(zone)
        // The line may break after each comma, but not within the day or the time.
        return (if (withZone || there == null) named else plain).format(moment.atZone(there ?: UTC)).split(", ").joinToString(", ") { it.replace(' ', '\u00A0') }
    }

    private val UTC = ZoneId.of("UTC")
    private val weekday = DateTimeFormatter.ofPattern("EEE, MMM d", Locale.US)

    /** Null for a time that isn't one: the database once let "infinity" in. */
    fun moment(at: String): Instant? = try {
        OffsetDateTime.parse(at).toInstant()
    } catch (_: DateTimeException) {
        null
    }

    private fun known(zone: String): ZoneId? = try {
        ZoneId.of(zone)
    } catch (_: DateTimeException) {
        null
    }

    /** "Sat, Dec 19" */
    fun day(at: String, zone: String): String? = moment(at)?.let { weekday.format(it.atZone(known(zone) ?: UTC)) }

    /** "Jan 4" */
    fun short(at: String, zone: String): String? = moment(at)?.let { Days.shortDay(Days.dayKey(at, (known(zone) ?: UTC).id)) }

    /** When it is for the [club], if its clock says something else then than [mine]. */
    fun clubTime(at: String, club: String, mine: String): String? {
        val moment = moment(at) ?: return null
        val there = known(club) ?: return null
        return if (there.rules.getOffset(moment) == (known(mine) ?: UTC).rules.getOffset(moment)) null else text(at, club, withZone = true)
    }
}
