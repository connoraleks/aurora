package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyReads
import live.bookworms.rules.Percent

/** What can be done with the buddy reads in a list, as of [today]: [open] one, or [answer] an invitation. */
internal class BuddyMoves(val me: String, val today: String, val busy: Boolean, val answer: (id: String, join: Boolean) -> Unit, val open: (id: String) -> Unit)

/** With why an answer didn't go through, over the page. */
@Composable
internal fun rememberBuddyMoves(store: BuddyStore, me: String, now: Instant, open: (id: String) -> Unit): BuddyMoves {
    val saving = rememberSaving("buddy reads")
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
    return BuddyMoves(me, now.atZone(ZoneId.systemDefault()).toLocalDate().toString(), saving.busy, { id, join -> saving.run { store.answer(id, join) } }, open)
}

/** A book you read together or are asked to, and how it stands (BuddyReadRowView on the iPhone). On the book's own page it isn't [named], and among other things it's [labelled]. */
@Composable
internal fun BuddyRow(read: BuddyRead, moves: BuddyMoves, named: Boolean, labelled: Boolean) {
    val mine = read.members.find { it.person.id == moves.me }?.percent
    val stands = listOfNotNull(
        "Buddy read".takeIf { labelled }, BuddyReads.with(read, moves.me),
        mine?.takeIf { read.joined }?.let { "you're at ${Percent.whole(it)}%" }, if (read.joined) BuddyReads.week(read, moves.today) else null,
    ).joinToString(" · ")
    val row = @Composable {
        TouchRow({ moves.open(read.id) }) {
            if (named) Box(Modifier.width(36.dp).clearAndSetSemantics {}) { BookCover(read.book.title, read.book.authors.firstOrNull(), read.book.coverUrl, Modifier.fillMaxWidth()) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(if (named) read.book.title else "Buddy read", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                Text(stands, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
            if (read.joined) Chevron()
        }
    }
    if (read.joined) row() else Beside(Modifier.fillMaxWidth(), gap = 12.dp, under = 0.dp, inset = if (named) 48.dp else 0.dp) {
        row()
        Row(Modifier.padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SmallPill("Join", { moves.answer(read.id, true) }, says = "Join, ${read.book.title}", enabled = !moves.busy, strong = true)
            SmallPill("Decline", { moves.answer(read.id, false) }, says = "Decline, ${read.book.title}", enabled = !moves.busy)
        }
    }
}
