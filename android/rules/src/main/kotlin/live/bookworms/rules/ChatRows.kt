package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

sealed interface ChatRow {
    val key: String

    /** Above a stretch of talk. */
    data class Time(override val key: String, val label: String) : ChatRow

    /** [first] shows who is talking: the ones after it are the same person's. */
    data class Said(val message: ChatMessage, val first: Boolean) : ChatRow {
        override val key get() = message.key
    }
}

/** How its lines stack up (src/domain/chat.ts). */
object ChatRows {
    /** What one person says within this long of their last one joins it. */
    private val RUN = Duration.ofMinutes(10)

    /** A quiet this long ends a stretch of talk. */
    private val QUIET = Duration.ofMinutes(60)

    private val clock = DateTimeFormatter.ofPattern("h:mm a", Locale.US)

    /** [messages] with the oldest first. */
    fun of(messages: List<ChatMessage>, zone: ZoneId, now: Instant): List<ChatRow> = buildList {
        var before: ChatMessage? = null
        for (one in messages) {
            val last = before
            val since = last?.let { Duration.between(Days.instant(it.at), Days.instant(one.at)) }
            val sameDay = last != null && Days.dayKey(last.at, zone.id) == Days.dayKey(one.at, zone.id)
            if (since == null || !sameDay || since >= QUIET) add(ChatRow.Time("time-${one.key}", stretch(one.at, sameDay, zone, now)))
            val joins = last != null && !last.isEvent && !one.isEvent && last.author?.id == one.author?.id && sameDay && since!! < RUN
            add(ChatRow.Said(one, first = !joins))
            before = one
        }
    }

    /** "Today", "Yesterday", "Sunday" within the week, then the date. */
    fun day(at: String, zone: ZoneId, now: Instant): String {
        val (day, today) = Days.dayKey(at, zone.id) to now.atZone(zone).toLocalDate().toString()
        val ago = Days.daysBetween(day, today)
        return when {
            ago <= 0 -> "Today"
            ago == 1 -> "Yesterday"
            ago < 7 -> Days.text(day, "EEEE")
            else -> Days.text(day, if (day.take(4) == today.take(4)) "EEE, MMM d" else "MMM d, yyyy")
        }
    }

    /** "7:05 PM" */
    fun time(at: String, zone: ZoneId): String = clock.format(Days.instant(at).atZone(zone))

    /** Above a stretch of talk: "Today 9:34 AM", and only "12:45 PM" for a later one the same day. */
    fun stretch(at: String, sameDay: Boolean, zone: ZoneId, now: Instant): String {
        val time = time(at, zone)
        if (sameDay) return time
        val day = day(at, zone, now)
        return if (day.last().isDigit()) "$day, $time" else "$day $time"
    }
}
