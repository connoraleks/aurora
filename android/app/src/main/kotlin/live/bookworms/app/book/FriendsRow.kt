package live.bookworms.app.book

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import java.time.Instant
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.BuddyMoves
import live.bookworms.app.friends.BuddyRow
import live.bookworms.app.friends.KnownBookNotes
import live.bookworms.app.friends.KnownBuddies
import live.bookworms.app.friends.NoteMoves
import live.bookworms.app.friends.NoteRow
import live.bookworms.app.friends.WaitingRow
import live.bookworms.rules.FriendNotes

/** What you and your friends sent each other about a book: first where you read it together, then what waits for you further on, then what came, then what you sent (BookFriendsRow on the iPhone). */
@Composable
internal fun FriendsRow(known: KnownBookNotes, together: KnownBuddies, me: String, covers: Boolean, now: Instant, moves: NoteMoves, buddies: BuddyMoves, again: () -> Unit, share: () -> Unit) {
    val notes = known.notes
    val reads = together.reads
    val none = notes?.run { waiting.isEmpty() && received.isEmpty() && sent.isEmpty() } == true
    // What's there is said, and that there's nothing only once both are known.
    val value = if (notes == null || none && reads == null || reads == null && together.old == null) null else FriendNotes.value(notes.waiting.size, reads.orEmpty().size, notes.received.size, notes.sent.size)
    FoldRow(R.drawable.groups, "Friends", value) {
        if (known.old != null || together.old != null) Beside(Modifier.fillMaxWidth()) {
            Text("Couldn't load these.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
            TextButton("Try again", again, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        } else if (notes == null || reads == null) Waiting("Loading")
        for (read in reads.orEmpty()) key(read.id) { BuddyRow(read, buddies, named = false, labelled = false) }
        if (notes != null) {
            if (none && reads?.isEmpty() == true) Text("Recommend this to a friend, leave them a note that waits at a spot in the book, or read it together.", color = Theme.colors.inkMuted, style = Theme.footnote)
            for (note in notes.waiting) key(note.id) { WaitingRow(note, named = false) }
            for (note in notes.received + notes.sent) key(note.id) { NoteRow(note, me, named = false, covers, now, moves) }
        }
        SmallPill("Share with friends", share, icon = R.drawable.send)
    }
}
