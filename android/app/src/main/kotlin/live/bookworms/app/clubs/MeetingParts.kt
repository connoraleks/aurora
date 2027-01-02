package live.bookworms.app.clubs

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.data.Meeting
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.addToCalendar
import live.bookworms.rules.Coming
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.Meetings

/** A meeting in a list: its name, when it is for you and where, and how many come. The whole of it leads there. */
@Composable
internal fun MeetingRow(meeting: Meeting, modifier: Modifier = Modifier, open: () -> Unit) =
    OpenRow(meeting.title, listOf(meeting.time(), meeting.place.orEmpty()), open, modifier, under = { Text(meeting.summary(), color = Theme.colors.inkMuted, style = Theme.footnote) })

/** The next one, under the book it's about (NextMeetingRow on the iPhone). It asks whether you come until you said so, and its own page takes another answer. */
@Composable
internal fun NextMeeting(meeting: Meeting, me: String, answer: (Coming?) -> Unit, open: () -> Unit) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
    val mine = meeting.answerOf(me)
    val time = meeting.time()
    // No line ends between a number and what it counts.
    val about = listOf(meeting.title, meeting.place.orEmpty(), meeting.summary().replace(Regex("(?<=\\d) "), "\u00A0")).filter { it.isNotEmpty() }.joinToString(" · ")
    val large = Theme.largeText
    val tag = @Composable { mine?.let { ClubTag(it.label, strong = it == Coming.Going) } ?: Unit }
    RowDivider()
    OpenRow(time, emptyList(), open, says = listOfNotNull("Next meeting", time, about, mine?.label).joinToString(", "), under = {
        Text(about, color = Theme.colors.inkMuted, style = Theme.footnote)
        if (large) tag()
    }, end = { if (!large) tag() })
    if (mine == null) ComingPills(meeting, me, answer)
}

/** Whether you come. Tapping what you said takes it back. Under one another when they don't fit beside each other. */
@Composable
internal fun ComingPills(meeting: Meeting, me: String, answer: (Coming?) -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
    val mine = meeting.answerOf(me)
    for (coming in Coming.entries) SmallPill(coming.label, { answer(coming.takeIf { it != mine }) }, on = coming == mine, strong = coming == mine)
}

internal fun Meeting.answerOf(me: String): Coming? = rsvps.find { it.userId == me }?.coming
internal fun Meeting.summary(): String = Meetings.summary(rsvps.map { it.coming })

/** In your own zone, which it names. */
internal fun Meeting.time(): String = MeetingTimes.text(at, ZoneId.systemDefault().id, withZone = true)

/** Only what opens in a browser. */
internal val Meeting.call: String? get() = video?.takeIf { Meetings.videoProblem(it) == null }

/** False when the phone has no calendar. One whose time isn't one can't be added. */
internal fun Context.addToCalendar(meeting: Meeting, club: String): Boolean {
    val start = MeetingTimes.moment(meeting.at) ?: return true
    val end = Meetings.end(meeting.at, meeting.ends) ?: return true
    return addToCalendar("${meeting.title} · $club", start, end, meeting.place, listOfNotNull(meeting.notes, meeting.call).joinToString("\n\n").ifEmpty { null })
}
