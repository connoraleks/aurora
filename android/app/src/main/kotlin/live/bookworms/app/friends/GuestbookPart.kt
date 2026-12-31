package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookplateView
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Guestbook
import live.bookworms.rules.Person
import live.bookworms.rules.ProfilePicture

/** What can be done in a guestbook. The page holds it, so what was begun stays when the guestbook scrolls away. */
internal class GuestbookMoves(val draft: Draft, val sign: suspend (words: String) -> Outcome, val remove: (id: String) -> Unit, val report: (id: String) -> Unit, val person: (username: String) -> Unit, val busy: Boolean)

/** With what lies over the page meanwhile: the question, the report, and why something didn't work. */
@Composable
internal fun guestbookMoves(model: PersonModel, person: (username: String) -> Unit): GuestbookMoves {
    var removing by rememberSaveable { mutableStateOf<String?>(null) }
    var reporting by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("guestbook")
    removing?.let { id -> Question("Remove this note?", "Remove", { saving.run { model.removeNote(id) } }, "It's deleted for good.") { removing = null } }
    reporting?.let { id -> ReportSheet("Report note", { reason, details -> model.reportNote(id, reason, details) }) { reporting = null } }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
    return GuestbookMoves(rememberDraft(), model::sign, { removing = it }, { reporting = it }, person, saving.busy)
}

/**
 * The notes friends left on a page, the newest first, and the box for yours (GuestbookSection on the
 * iPhone). [notes] are null while nobody knows, and [failed] says that they couldn't be asked. Your own
 * page is [yours], and only a [friend]'s can be signed.
 */
@Composable
internal fun GuestbookPart(notes: List<GuestbookNote>?, failed: Boolean, first: String, me: (Person) -> Boolean, yours: Boolean, friend: Boolean, covers: Boolean, now: Instant, moves: GuestbookMoves) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    PageTitle(Guestbook.title(first, yours))
    if (friend) GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // The field says it to TalkBack.
            Text("Sign $first's guestbook", Modifier.clearAndSetSemantics {}, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            WriteBox(moves.draft, "You HAVE to read Piranesi next…", Guestbook.MOST, Guestbook.MOST + 1, "Post note", "Sign $first's guestbook", moves.sign)
        }
    }
    val said = when {
        notes == null -> if (failed) "Couldn't load the notes." else null
        notes.isNotEmpty() -> null
        yours -> "Friends can leave you notes here: a rec, a hello, a “you HAVE to read this.”"
        else -> "No notes yet. Be the first."
    }
    if (said != null) GlassPanel(Modifier.fillMaxWidth()) { Text(said, color = Theme.colors.inkMuted, style = Theme.footnote) }
    for (note in notes.orEmpty()) key(note.id) { Note(note, note.author?.let(me) == true, yours, covers, now, moves) }
}

/** Their bookplate signs the note: in the picture's place when it is their picture or they have none, or as a small mark by the name. */
@Composable
private fun Note(note: GuestbookNote, own: Boolean, yours: Boolean, covers: Boolean, now: Instant, moves: GuestbookMoves) = GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
    val who = note.author
    val name = who?.displayName ?: "Someone"
    val stands = note.plate?.takeIf { ProfilePicture.plateStandsFor(who?.avatarUrl) }
    SaidRow(
        name, note.at, note.body, covers, now, SaidMoves("note", "Remove", { moves.remove(note.id) }, { moves.report(note.id) }, own, yours, moves.busy), Modifier.padding(14.dp),
        open = who?.let { { moves.person(it.username) } },
        beside = note.plate?.takeIf { stands == null }?.let { { BookplateView(it, Modifier.size(22.dp), owner = name) } },
    ) { if (stands != null) BookplateView(stands, Modifier.size(36.dp), decorative = true) else Avatar(who?.avatarUrl, name, Modifier.size(36.dp)) }
}
