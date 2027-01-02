package live.bookworms.app.friends

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import kotlin.math.round
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Question
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.label
import live.bookworms.app.push.alertsAreOn
import live.bookworms.app.share.ButtonIcon
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.Chapters
import live.bookworms.rules.Meetings
import live.bookworms.rules.ScheduleChapter
import live.bookworms.rules.Words

/** What a book can be split by. */
data class ScheduleSource(val chapters: List<ScheduleChapter>, val pages: Int?)

suspend fun Backend.scheduleSource(bookId: String): ScheduleSource = coroutineScope {
    val pages = async { bookPages(bookId) }
    val lists = chapters(bookId)
    ScheduleSource(Chapters.merge(lists.text, lists.audio, lists.audioSeconds?.toDouble()).map { ScheduleChapter(it.title, it.endPercent) }, pages.await()?.takeIf { it > 0 })
}

/** The days and the weeks as they're being changed. [round] counts how often they were split. */
@Serializable
private data class Planned(val span: ReadSpan, val weeks: List<BuddyWeek>, val round: Int = 0) {
    /** Weeks for other days are kept aside, in case those come back. */
    val fits get() = weeks.isEmpty() || weeks.first().starts == span.starts && weeks.last().ends == span.ends
    val kept get() = if (fits) weeks else emptyList()
}

/** A host picks the days of a buddy read, has the book split into weeks and says what each covers (BuddyScheduleSheet on the iPhone). */
@Composable
internal fun ScheduleSheet(read: BuddyRead, source: suspend () -> ScheduleSource, store: BuddyStore, today: String, close: () -> Unit) {
    // Out here, because what's in a sheet doesn't remember while the phone turns.
    val first = rememberSaveable(saver = keptAsText<Planned>()) {
        val starts = read.starts ?: read.ends?.let { minOf(it, today) } ?: today
        Planned(ReadSpan.from(starts).let { span -> read.ends?.let(span::endingOn) ?: span }, read.weeks)
    }
    val some = rememberSaveable { read.starts != null || read.ends != null || read.weeks.isNotEmpty() }
    var draft by rememberSaveable(stateSaver = keptAsText<Planned>()) { mutableStateOf(first) }
    var clears by rememberSaveable { mutableStateOf(false) }
    val saving = rememberSaving("schedule of ${read.id}")
    val scope = rememberCoroutineScope()
    var known by remember { mutableStateOf<ScheduleSource?>(null) }
    var trouble by remember { mutableStateOf<Old?>(null) }
    val ask: suspend () -> Unit = {
        try {
            known = source()
            trouble = null
        } catch (e: BackendError) {
            trouble = if (e.isOffline) Old.Offline else Old.Failed
        }
    }
    LaunchedEffect(Unit) { ask() }

    val wrong = draft.kept.map { week ->
        val label = week.label.trim()
        if (label.isEmpty()) "Say what this week covers." else Meetings.tooLong(label, BuddySchedule.LONGEST_LABEL)
    }
    AppSheet(
        "Schedule",
        close = {
            saving.left(store.notes::show)
            close()
        },
        unsaved = draft.span != first.span || draft.weeks != first.weeks, done = saving.done(false), full = true,
        action = SheetAction("Save", saving.busy, wrong.all { it == null }) { saving.run { store.schedule(read.id, draft.span.starts, draft.span.ends, draft.kept) } },
    ) {
        val waits = if (alertsAreOn()) "" else " This phone can't alert you yet, so yours waits in your notifications."
        val count = BuddySchedule.count(draft.span.starts, draft.span.ends)
        FormPart(known?.let { "${it.hint(count)} Everyone gets a reminder the morning each week starts.$waits" }, (saving.answer as? Outcome.Failed)?.words) {
            ReadDays(draft.span) { draft = draft.copy(span = it) }
        }
        FormPart("The dates changed. Split it again to fit them, or save the dates without weeks.".takeIf { !draft.fits }) {
            if (known == null) trouble?.let { NotLoaded(it, "the book's chapters") { ask() } }
            PillButton(
                if (draft.weeks.isEmpty()) "Split it into weeks" else "Split it again",
                { known?.let { draft = Planned(draft.span, BuddySchedule.split(draft.span.starts, draft.span.ends, it.chapters, it.pages), draft.round + 1) } },
                Modifier.fillMaxWidth(), PillKind.Secondary, enabled = known != null && !saving.busy, icon = { ButtonIcon(R.drawable.calendar, PillKind.Secondary) },
            )
        }
        draft.kept.forEachIndexed { at, week ->
            key(draft.round, at) {
                FormPart(wrong = wrong[at]) {
                    Text(week.days(at), color = Theme.colors.inkMuted, style = Theme.footnote)
                    val text = rememberTextFieldState(week.label)
                    GlassField(
                        text, "What week ${at + 1} covers", wrong = wrong[at] != null, enabled = !saving.busy, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Next),
                        onChange = { draft = draft.copy(weeks = draft.weeks.mapIndexed { i, one -> if (i == at) one.copy(label = "${text.text}") else one }) },
                    )
                }
            }
        }
        if (some) TextButton("Clear the schedule", { clears = true }, enabled = !saving.busy, color = Theme.colors.danger)
    }
    if (clears) Question("Clear the schedule?", "Clear", { saving.run { store.schedule(read.id, null, null, emptyList()) } }, "The dates and weeks go, and so do the reminders.") { clears = false }
}

/** "4 weeks, split by chapter." */
private fun ScheduleSource.hint(count: Int): String {
    val how = if (chapters.size >= count) "chapter." else if (pages != null) "page." else "percent (this book has no chapter list yet)."
    return "${Words.counted(count, "week")}${if (count == BuddySchedule.MOST_WEEKS) " at most" else ""}, split by $how"
}
