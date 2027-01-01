package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlin.math.round
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.library.Held
import live.bookworms.app.library.says
import live.bookworms.rules.BookVote

/** A line with what can be done about it at its [end], or under it where the text is large. */
@Composable
internal fun Ending(end: (@Composable () -> Unit)?, line: @Composable (Modifier) -> Unit) = when {
    end == null -> line(Modifier.fillMaxWidth())
    Theme.largeText -> Column(Modifier.fillMaxWidth().padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        line(Modifier.fillMaxWidth())
        end()
    }
    else -> Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        line(Modifier.weight(1f))
        end()
    }
}

/** A book in the vote, who put it there and why (NominationLabel on the iPhone). It opens, to read about before you vote. */
@Composable
internal fun NominationRow(its: Nomination, doors: ClubDoors, end: (@Composable () -> Unit)? = null) = Ending(end) { modifier ->
    Held(its.book.id, modifier) { hold ->
        val book = its.book
        Row(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            // The words beside it lead to the same page.
            Box(Modifier.clearAndSetSemantics {}.combinedClickable(onLongClick = hold?.act) { doors.book(book.id) }) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(40.dp), small = true) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act) { doors.book(book.id) }.heightIn(min = 48.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(book.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
                }
                val quiet = Theme.footnote.copy(color = Theme.colors.inkMuted)
                // Nobody's own: the lists it's on put it there.
                if (its.club) Text(its.pitch ?: "From the wishlists", style = quiet)
                else {
                    val by = "Nominated by ${its.by?.displayName ?: "a member"}"
                    if (its.by == null) Text(by, style = quiet)
                    else Box(Modifier.reaching().clickable(role = Role.Button) { doors.person(its.by.username) }.heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) { Text(by, Modifier.seen(), style = quiet) }
                    if (!its.pitch.isNullOrBlank()) Text("“${its.pitch}”", style = quiet.copy(fontStyle = FontStyle.Italic))
                }
            }
        }
    }
}

/** The books of a round whose nominations are over, as its first step shows them (NominatedBefore on the iPhone). */
@Composable
internal fun NominatedBefore(detail: RoundDetail, doors: ClubDoors, steps: @Composable () -> Unit) = VoteCard(detail.round.title, BookVote.onTheBallot(detail.round.status, detail.nominations.size), steps) {
    Lines(detail.nominations, { it.id }) { NominationRow(it, doors) }
}
