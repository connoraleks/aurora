package live.bookworms.app.messages

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Theme
import live.bookworms.app.shelves.ShelfMark
import live.bookworms.rules.ChatBook
import live.bookworms.rules.SharedShelf

/** A book somebody shared by its link: its cover, who wrote it, and where it stands in your own library. A finger that stays [holds][hold] it. */
@Composable
internal fun BookLinkCard(book: ChatBook, mine: SharedShelf.Mine?, modifier: Modifier = Modifier, hold: (() -> Unit)? = null, open: () -> Unit) = OnCard {
    val shape = RoundedCornerShape(18.dp)
    val cover = @Composable { Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(48.dp)) } }
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(book.title, color = Theme.colors.ink, maxLines = if (Theme.largeText) 6 else 3, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            if (mine != null) ShelfMark(mine)
        }
    }
    Box(modifier.widthIn(max = 288.dp).clip(shape).background(Theme.card.surface).border(1.dp, Theme.card.line, shape).combinedClickable(onClickLabel = "Open the book", role = Role.Button, onLongClick = hold, onClick = open).padding(horizontal = 14.dp, vertical = 12.dp)) {
        if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            cover()
            words(Modifier)
        } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            cover()
            words(Modifier.weight(1f, fill = false))
        }
    }
}
