package live.bookworms.app.clubs

import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.Held
import live.bookworms.rules.ClubShowing

/** What a shared link shows before you join (ClubShowingCard on the iPhone): what the club is choosing from or has up next, and each book with the way to its page. */
@Composable
internal fun ShownBooks(club: String, showing: ClubShowing, enabled: Boolean, open: (bookId: String) -> Unit) = TitledCard(showing.heading(club)) {
    Hint(showing.line)
    if (showing.books.isNotEmpty()) Lines(showing.books, { it.book.id }) { (book, facts) ->
        Held(book) { hold ->
            OpenRow(book.title, listOf(book.authors.joinToString()), { open(book.id) }, enabled = enabled, chevron = false, hold = hold, under = {
                if (facts.isNotEmpty()) Text(facts, color = Theme.colors.inkMuted, style = Theme.footnote)
            }) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(48.dp), small = true) }
        }
    }
    showing.rest?.let { SmallPrint(it) }
}
