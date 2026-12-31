package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.book.QuoteLine
import live.bookworms.app.book.Quoting
import live.bookworms.app.book.forYours
import live.bookworms.app.data.PageQuote
import live.bookworms.app.data.TheirQuotes
import live.bookworms.app.design.Choice
import live.bookworms.app.design.CoverGrid
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.Quotes
import live.bookworms.rules.SpaceBook

/** What a line on a page has open over it, and the book it's from. */
@Serializable
internal data class PageQuoting(val book: SpaceBook, val what: Quoting)

/** What's done with a line on a page: [pin] it or take it off, [say] what didn't work, and [open] something over the page. A book you have is as long as your copy ([pages]). */
internal class PageQuoteMoves(val pin: (PageQuote) -> Unit, val say: (String) -> Unit, val pages: (bookId: String) -> Int?, val open: (PageQuoting) -> Unit)

/** Whether there's something to say about them. On your own page there always is. */
internal fun TheirQuotes.show(yours: Boolean): Boolean = yours || quotes.isNotEmpty() || Quotes.lockedOnPage(locked) != null

/**
 * The lines somebody saved, the pinned ones first (ProfileQuotesSection on the iPhone). One of a book
 * you haven't started is covered, and those further on in a book you're reading are only counted.
 */
@Composable
internal fun PageQuotes(all: TheirQuotes, title: String, yours: Boolean, covers: Boolean, moves: PageQuoteMoves, book: (bookId: String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    PageTitle(title, end = if (all.total > 0) ({ Text("${all.total}", color = Theme.colors.inkMuted, style = Theme.footnote) }) else null)
    if (yours && all.quotes.isEmpty()) GlassPanel(Modifier.fillMaxWidth()) {
        Text("Lines you save from your books show here. Add one from any book's page, or select text while reading in the app. Pin up to three favorites to the top.", color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    CoverGrid(all.quotes, 280.dp, { it.quote.id }, gap = 16.dp) { one ->
        val quote = one.quote
        val open = { what: Quoting -> moves.open(PageQuoting(one.book, what)) }
        GlassPanel(Modifier.fillMaxWidth()) {
            QuoteLine(quote, one.book, covers && !yours, moves.say, { open(Quoting.Picture(quote)) }, Quotes.COVERED_ON_PAGE, by = { From(one.book, book) }) {
                if (yours) forYours(quote, { open(Quoting.Edit(quote, moves.pages(one.book.id))) }, { moves.pin(one) }, { open(Quoting.Delete(quote.id)) })
                else add(Choice("Report", R.drawable.flag, apart = true) { open(Quoting.Report(quote.id)) })
            }
        }
    }
    val further = all.total - all.quotes.size
    listOfNotNull(if (further > 0) "$further more on ${if (yours) "your" else "their"} books' pages." else null, Quotes.lockedOnPage(all.locked))
        .takeIf { it.isNotEmpty() }?.let { Text(it.joinToString(" "), color = Theme.colors.inkMuted, style = Theme.footnote) }
}

/** The book a line is from, which leads there. */
@Composable
private fun From(book: SpaceBook, open: (bookId: String) -> Unit) =
    Box(Modifier.reaching().clickable(onClickLabel = "Open the book", role = Role.Button) { open(book.id) }.defaultMinSize(48.dp, 48.dp), contentAlignment = Alignment.CenterStart) {
        Text(book.title, Modifier.seen(), color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    }
