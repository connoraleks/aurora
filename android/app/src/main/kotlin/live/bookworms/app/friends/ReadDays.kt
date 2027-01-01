package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import kotlinx.serialization.Serializable
import live.bookworms.app.book.Day
import live.bookworms.app.book.PickDay
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.Days

/** The first and the last day of reading something together, never further apart than the database takes. */
@Serializable
internal data class ReadSpan(val starts: String, val ends: String) {
    /** As late as it can end. */
    val lastEnd get() = Days.addDays(starts, BuddySchedule.LONGEST_DAYS)

    /** A [day] past the end takes the end along. */
    fun startingOn(day: String): ReadSpan = ReadSpan(day, if (day > ends) Days.addDays(day, Days.daysBetween(starts, ends)) else ends).run { endingOn(ends) }

    fun endingOn(day: String): ReadSpan = copy(ends = day.coerceIn(starts, lastEnd))

    companion object {
        /** Four weeks from [today]. */
        fun from(today: String) = ReadSpan(today, Days.addDays(today, 27))
    }
}

/** Both days, each picked in the phone's calendar. */
@Composable
internal fun ReadDays(span: ReadSpan, pick: (ReadSpan) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    var picking by rememberSaveable { mutableStateOf<String?>(null) }
    Day("Start", span.starts) { picking = "start" }
    Day("Finish by", span.ends) { picking = "end" }
    when (picking) {
        // As far ahead as anybody plans.
        "start" -> PickDay(span.starts, Days.addDays(span.starts, 3_650), { picking = null }) { pick(span.startingOn(it)) }
        "end" -> PickDay(span.ends, span.lastEnd, { picking = null }, first = span.starts) { pick(span.endingOn(it)) }
    }
}
