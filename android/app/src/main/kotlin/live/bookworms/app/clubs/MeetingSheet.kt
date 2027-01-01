package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.Duration
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.book.PickDay
import live.bookworms.app.book.PickedField
import live.bookworms.app.data.Club
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.MeetingPlan
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickField
import live.bookworms.app.design.PickTime
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.Meetings

/** What's picked rather than written: the day and the minute of it on this phone's clock, how many minutes it takes, and the book. */
@Serializable
private data class Picks(val day: String, val minute: Int, val length: Int, val clubBookId: String?)

private enum class Picking { Day, Time }

/** When a club meets next, or anew when and where for a [meeting] that's there (MeetingFormSheet on the iPhone). That one keeps its own time zone. */
@Composable
internal fun MeetingSheet(model: MeetingsModel, club: Club, meeting: Meeting?, close: () -> Unit) {
    val here = rememberSaveable { ZoneId.systemDefault().id }
    val form = rememberSaveable { UUID.randomUUID().toString() }
    val title = rememberTextFieldState(meeting?.title ?: "Book club")
    val place = rememberTextFieldState(meeting?.place.orEmpty())
    val video = rememberTextFieldState(meeting?.video.orEmpty())
    val notes = rememberTextFieldState(meeting?.notes.orEmpty())
    val begins = meeting?.let { MeetingTimes.moment(it.at) }
    val first = rememberSaveable(saver = keptAsText<Picks>()) {
        val (day, minute) = begins?.let { MeetingTimes.onClock(it, here) } ?: ("${LocalDate.parse(MeetingTimes.onClock(model.now(), here).first).plusWeeks(1)}" to 19 * 60)
        Picks(day, minute, meeting?.let { Meetings.minutes(it.at, it.ends) } ?: Meetings.USUAL, if (meeting == null) club.books.find { it.current }?.id else meeting.clubBookId)
    }
    var picks by rememberSaveable(stateSaver = keptAsText<Picks>()) { mutableStateOf(first) }
    var picking by rememberSaveable { mutableStateOf<Picking?>(null) }
    /** The link that was no link when you wanted to save it. */
    var tried by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("meeting ${meeting?.id ?: club.id}")

    val moved = picks.day != first.day || picks.minute != first.minute
    val at = begins?.takeIf { !moved } ?: MeetingTimes.moment(picks.day, picks.minute, here)
    val zone = meeting?.zone ?: here
    val books = club.books.map { it.id to it.book.title }.let { its -> if (meeting?.clubBookId == null || its.any { it.first == meeting.clubBookId }) its else its + (meeting.clubBookId to (meeting.book?.title ?: "This meeting's book")) }
    val called = title.words()
    val link = video.words()
    val tooLong = listOf(called to Meetings.LONGEST_TITLE, place.words() to Meetings.LONGEST_PLACE, link to Meetings.LONGEST_LINK, notes.words() to Meetings.LONGEST_NOTES).map { (words, most) -> Meetings.tooLong(words, most) }
    val noLink = Meetings.videoProblem(link).takeIf { tried == link }

    AppSheet(
        if (meeting == null) "Schedule a meeting" else "Edit meeting",
        close = {
            saving.left { model.notes.show(it) }
            close()
        },
        unsaved = picks != first || called != (meeting?.title ?: "Book club") || place.words() != meeting?.place.orEmpty() || link != meeting?.video.orEmpty() || notes.words() != meeting?.notes.orEmpty(),
        done = saving.done(unsaved = false),
        action = SheetAction("Save", saving.busy, called.isNotEmpty() && tooLong.all { it == null }) {
            if (Meetings.videoProblem(link) != null) tried = link
            else {
                val plan = MeetingPlan(called, at, at + Duration.ofMinutes(picks.length.toLong()), zone, place.said(), video.said(), notes.said(), picks.clubBookId?.takeIf { id -> books.any { it.first == id } })
                saving.run { model.save(meeting?.id, plan, form) }
            }
        },
    ) {
        FormPart(wrong = tooLong[0]) {
            GlassField(title, "Title", wrong = tooLong[0] != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Next))
        }
        val clubs = MeetingTimes.clubTime("$at", zone, here)?.let { "Club time: $it" }
        val passed = if ((meeting == null || moved) && at < model.now()) "That time has passed." else null
        FormPart(listOfNotNull(clubs, passed).joinToString("\n").ifEmpty { null }) {
            Heading("Starts")
            val day = @Composable { at: Modifier -> Days.text(picks.day, "EEE, MMM d, yyyy").let { PickedField("Day", it, R.drawable.calendar, "Pick a day", at, shown = it) { picking = Picking.Day } } }
            val time = @Composable { at: Modifier -> MeetingTimes.clock(picks.minute).let { PickedField("Time", it, R.drawable.clock, "Pick a time", at, shown = it) { picking = Picking.Time } } }
            if (Theme.largeText) {
                day(Modifier)
                time(Modifier)
            } else Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                day(Modifier.weight(3f))
                time(Modifier.weight(2f))
            }
        }
        FormPart {
            val lengths = (Meetings.LENGTHS + first.length).distinct().sorted()
            Heading("Length")
            PickField("Length", lengths.map(Meetings::length), lengths.indexOf(picks.length)) { picks = picks.copy(length = lengths[it]) }
        }
        FormPart(wrong = tooLong[1]) {
            GlassField(place, "Where (optional)", wrong = tooLong[1] != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Next))
        }
        FormPart(wrong = tooLong[2] ?: noLink) {
            GlassField(video, "Video link, https://… (optional)", wrong = (tooLong[2] ?: noLink) != null, keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, KeyboardType.Uri, ImeAction.Next))
        }
        if (books.isNotEmpty()) FormPart {
            Heading("Book")
            PickField("Book", listOf("None") + books.map { it.second }, books.indexOfFirst { it.first == picks.clubBookId } + 1) { picks = picks.copy(clubBookId = books.getOrNull(it - 1)?.first) }
        }
        FormPart(wrong = tooLong[3] ?: (saving.answer as? Outcome.Failed)?.words) {
            Heading("Notes")
            GlassField(notes, "Chapters to cover, what to bring…", lines = 8, least = 3, wrong = tooLong[3] != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
        }
    }
    when (picking) {
        // As far ahead as anybody plans.
        Picking.Day -> PickDay(picks.day, "${LocalDate.parse(first.day).plusYears(10)}", { picking = null }) { picks = picks.copy(day = it) }
        Picking.Time -> PickTime(picks.minute, { picking = null }) { picks = picks.copy(minute = it) }
        null -> {}
    }
}

private fun TextFieldState.words() = text.trim().toString()
private fun TextFieldState.said() = words().ifEmpty { null }
