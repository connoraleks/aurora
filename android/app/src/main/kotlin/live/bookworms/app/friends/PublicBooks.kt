package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.rules.PublicPage
import live.bookworms.rules.Words

/** What anybody may open, in place of a bookcase that isn't shared with you (PublicPageBooks on the iPhone). */
@Composable
internal fun PublicBooks(page: PublicPage, firstName: String, open: (bookId: String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
    if (page.isEmpty) Said("$firstName hasn't added any books yet.")
    if (page.reading.isNotEmpty()) Part("Reading now") { for (row in page.reading) ReadingRow(row, open) }
    if (page.topBooks.isNotEmpty()) TopEight(page.topBooks, Words.possessive(firstName), open)
    if (page.finished.isNotEmpty()) Part(page.finishedHeading) { Eight(page.finished, { it.book.id }) { FinishedBook(it, open) } }
}

@Composable
private fun Part(title: String, content: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    PageTitle(title)
    content()
}

@Composable
private fun ReadingRow(row: PublicPage.Reading, open: (bookId: String) -> Unit) {
    val book = row.book
    val author = book.authors.firstOrNull()
    PageCover(book, open, says = "${listOfNotNull(book.title, author).joinToString(" by ")}, ${row.percent}%") {
        GlassPanel(Modifier.fillMaxWidth(), padding = 14.dp) {
            BesideCover(book, 56.dp) {
                Text(book.title, maxLines = if (Theme.largeText) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(18))
                if (author != null) Text(author, color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    ProgressLine(row.percent.toDouble(), Modifier.weight(1f))
                    Text("${row.percent}%", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
                }
            }
        }
    }
}

@Composable
private fun FinishedBook(row: PublicPage.Finished, open: (bookId: String) -> Unit) {
    val rating = row.rating
    PageCover(row.book, open, says = listOfNotNull(row.book.title, rating?.let(Words::formatStars)).joinToString()) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Lit(row.book, Modifier.fillMaxWidth())
            if (rating != null) Stars(rating, Modifier.padding(top = 6.dp), size = 10.dp)
        }
    }
}
