package live.bookworms.app.shelves

import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.clubs.SunkenPanel
import live.bookworms.app.data.Cheered
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.CheerBar
import live.bookworms.app.friends.Entry
import live.bookworms.app.friends.Face
import live.bookworms.app.friends.Headline
import live.bookworms.app.friends.NewestReply
import live.bookworms.app.friends.ReviewMoves
import live.bookworms.rules.Cheers
import live.bookworms.rules.Reviews
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves

private val Panel = RoundedCornerShape(18.dp)
private val Tile = RoundedCornerShape(6.dp)

/** A shelf a friend shared, as a line of Activity (ShelfActivityRow on the iPhone): its name over its first books, how many of them you've read, and what friends gave and said. */
@Composable
internal fun SharedShelfRow(shelf: SharedShelf, moves: ReviewMoves) {
    val doors = moves.doors
    val replies = { doors.shelf(shelf.id, true) }
    Entry(
        // Their name beside it leads there too.
        { Box(Modifier.clearAndSetSemantics {}) { Box(Modifier.clip(CircleShape).clickable { doors.person(shelf.owner.username) }) { Face(shelf.owner, reading = false, 36.dp) } } },
        shelf.sharedAt.orEmpty(),
        {
            SunkenPanel(Modifier.clip(Panel).clickable(onClickLabel = "Open the shelf", role = Role.Button) { doors.shelf(shelf.id, false) }) {
                Text(shelf.name, style = Theme.display(20))
                if (shelf.books.isNotEmpty()) FirstBooks(shelf)
                Text(SharedShelves.feedFacts(shelf), color = Theme.colors.inkMuted, style = Theme.footnote)
            }
            CheerBar(Cheers.tally(shelf.cheers, moves.me), { cheer, give -> moves.cheer(Cheered.Shelf(shelf.id), cheer, give) }) { SmallPill(Reviews.replyLabel(shelf.replyCount), replies, icon = R.drawable.comment) }
            shelf.lastReply?.takeIf { shelf.replyCount > 0 }?.let { NewestReply(it.authorName, it.body, moves.covers, replies) }
        },
    ) { Headline(shelf.owner.displayName, shelf.owner, AnnotatedString("shared a shelf"), doors) }
}

/** The books are named on its page. */
@Composable
private fun FirstBooks(shelf: SharedShelf) = FlowRow(Modifier.fillMaxWidth().clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
    for (entry in shelf.books) BookCover(entry.book.title, entry.book.authors.firstOrNull(), entry.book.coverUrl, Modifier.width(36.dp), small = true)
    SharedShelves.more(shelf)?.let { more ->
        Box(Modifier.widthIn(min = 36.dp).height(54.dp).border(1.dp, Theme.colors.line, Tile).padding(horizontal = 4.dp), contentAlignment = Alignment.Center) { Text(more, color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote) }
    }
}
