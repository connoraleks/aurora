package live.bookworms.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.FriendNote
import live.bookworms.app.data.WaitingNote
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Choice
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.NoteKind
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** What can be done with a note. Taking it away is asked about first. [run] does one more thing and says when it didn't happen. */
internal class NoteMoves(val remove: (FriendNote) -> Unit, val report: (FriendNote) -> Unit, val person: (username: String) -> Unit, val run: (suspend () -> Outcome) -> Unit, val busy: Boolean)

/** A note that's about to go: whether it's yours, and who else had it. */
@Serializable
private data class Going(val id: String, val mine: Boolean, val first: String)

/** With what lies over the page meanwhile: the question, the report, and why something didn't work. */
@Composable
internal fun rememberNoteMoves(store: NotesStore, me: String, person: (username: String) -> Unit): NoteMoves {
    var going by rememberSaveable(stateSaver = keptAsText<Going?>()) { mutableStateOf(null) }
    var reporting by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("notes")
    going?.let { note ->
        Question(
            if (note.mine) "Take this back?" else "Remove this?", if (note.mine) "Take back" else "Remove", { saving.run { store.remove(note.id) } },
            if (note.mine) "It's deleted, and ${note.first} won't see it anymore." else "It's deleted for both of you.",
        ) { going = null }
    }
    reporting?.let { id -> ReportSheet("Report note", { reason, details -> store.report(id, reason, details) }) { reporting = null } }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
    return NoteMoves({ going = Going(it.id, it.author?.id == me, Words.firstName(it.recipient?.displayName ?: "Your friend")) }, { reporting = it.id }, person, saving::run, saving.busy)
}

/** What it is, in a line. [named]: with the book's title, where it isn't on that book's page. */
private fun FriendNote.line(mine: Boolean, name: String, named: Boolean): String {
    val title = book?.title?.takeIf { named }
    val at = FriendNotes.spot(percent ?: 0.0)
    val within = title?.let { " in $it" }.orEmpty()
    return when (kind) {
        NoteKind.Recommend -> if (mine) "You recommended ${title ?: "this"} to $name" else "$name thinks you'd like ${title ?: "this"}"
        NoteKind.Spot -> if (mine) "You left a note at $at for $name$within" else "$name left you a note at $at$within"
    }
}

/** A book that was recommended, or a note you may read, and how one of yours is doing (FriendNoteRowView on the iPhone). Away from its book there's a way to [open] that. */
@Composable
internal fun NoteRow(note: FriendNote, me: String, named: Boolean, covers: Boolean, now: Instant, moves: NoteMoves, open: (() -> Unit)? = null) {
    val mine = note.author?.id == me
    val other = if (mine) note.recipient else note.author
    val name = other?.displayName ?: "Someone"
    // Without words there's nothing to report.
    val menu = !mine && note.body != null
    var asked by remember { mutableStateOf(false) }
    val does = @Composable {
        if (menu) MenuButton("More for ${Words.possessive(name)} note", asked, { asked = it }, choices = listOf(Choice("Remove", R.drawable.remove, danger = true, enabled = !moves.busy) { moves.remove(note) }, Choice("Report", R.drawable.flag, apart = true) { moves.report(note) }))
        else TextButton(if (mine) "Take back" else "Remove", { moves.remove(note) }, enabled = !moves.busy, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
    }
    SaidLine(name, other?.let { { moves.person(it.username) } }, Modifier.padding(vertical = 6.dp), if (menu) ({ asked = true }) else null, does, { Avatar(other?.avatarUrl, name, Modifier.size(32.dp)) }, {
        if (open != null) TextButton("See the book", open, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    }) {
        Text(note.line(mine, name, named), color = Theme.colors.inkMuted, style = Theme.callout)
        note.body?.let { Text(WordFilter.shown(it, covers), color = Theme.colors.ink, style = Theme.body) }
        val at = Days.noteTime(Days.instant(note.at), now, ZoneId.systemDefault())
        Text(if (mine) "${FriendNotes.sent(note.kind, note.percent, note.reachedAt != null, note.added, Words.firstName(name))} · $at" else at, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** One that waits for you further on: who left it and where it opens, and nothing else, because nobody here knows more. It may [open] the book. */
@Composable
internal fun WaitingRow(note: WaitingNote, named: Boolean, open: (() -> Unit)? = null) = TouchRow(open, gap = 0.dp) {
    Box(Modifier.size(48.dp, 32.dp), contentAlignment = Alignment.CenterStart) {
        Box(Modifier.size(32.dp).background(Theme.colors.surfaceSunken, CircleShape), contentAlignment = Alignment.Center) { TextIcon(R.drawable.lock, 16.dp, Theme.colors.accent) }
    }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text("${note.author.displayName} left you a note${if (named) " in ${note.book.title}" else ""}", style = Theme.callout)
        Text("${FriendNotes.waiting(note.percent)}.", color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
