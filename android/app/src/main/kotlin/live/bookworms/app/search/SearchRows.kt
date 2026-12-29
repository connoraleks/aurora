package live.bookworms.app.search

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.library.key
import live.bookworms.rules.Author
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SearchPlace

/** A book of yours. */
@Composable
internal fun LibraryLine(row: ShelfRow, open: () -> Unit) =
    OpenRow(row.book.title, listOfNotNull(row.book.authors.joinToString(), SearchMatch.statusLabel(row.status)), open, chevron = false) { Cover(row.book.title, row.book.authors, row.coverUrl) }

@Composable
private fun Cover(title: String, authors: List<String>, url: String?) =
    Box(Modifier.clearAndSetSemantics {}) { BookCover(title, authors.firstOrNull(), url, Modifier.width(COVER), small = true) }

private val COVER = 40.dp
private val GAP = 12.dp

/** What the rows of found books can do. [added] holds the ones added right here, by their key. */
internal class CatalogMoves(val added: Set<String>, val busy: Set<String>, val copy: (FoundBook) -> ShelfRow?, val open: (FoundBook) -> Unit, val add: (FoundBook, status: String) -> Unit)

/**
 * A book from the catalogs. It opens its page, so you can look before you add it, or goes straight
 * on Want to read. "Reading it now?" then takes that button's place, for one you've begun already.
 */
@Composable
internal fun CatalogLine(book: FoundBook, moves: CatalogMoves) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val large = Theme.largeText
    // From here "Want to read" fits beside a title in words. Else it's a plus, and the title has the room.
    val roomy = maxWidth >= 420.dp * LocalDensity.current.fontScale
    val copy = moves.copy(book)
    val status = copy?.status ?: "want_to_read"
    // Unless you took it out again.
    val added = book.key in moves.added && copy != null
    val asks = added && status == "want_to_read"
    val busy = book.key in moves.busy
    val line = @Composable { modifier: Modifier ->
        OpenRow(
            book.title, listOfNotNull(book.authors.joinToString(), book.publishedYear?.toString()), { moves.open(book) }, modifier, enabled = !busy, chevron = false,
            strong = when {
                added -> if (asks) "Added to Want to read" else SearchMatch.statusLabel(status)
                copy != null -> book.copy(shelf = copy.status).knownLabel
                else -> book.knownLabel
            },
        ) { Cover(book.title, book.authors, book.coverUrl) }
    }
    val button: (@Composable () -> Unit)? = when {
        asks -> ({ SmallPill("Reading it now?", { moves.add(book, "reading") }, says = "Reading it now? ${book.title}", enabled = !busy) })
        added || copy != null || book.shelf != null -> null
        roomy || large -> ({ SmallPill("Want to read", { moves.add(book, "want_to_read") }, says = "Want to read ${book.title}", enabled = !busy) })
        else -> ({ PlusPill("Want to read ${book.title}", !busy) { moves.add(book, "want_to_read") } })
    }
    when {
        button == null -> line(Modifier)
        large || asks && !roomy -> Column {
            line(Modifier)
            Box(Modifier.padding(start = if (large) 0.dp else COVER + GAP, bottom = 10.dp)) { button() }
        }
        else -> Row(horizontalArrangement = Arrangement.spacedBy(GAP), verticalAlignment = Alignment.CenterVertically) {
            line(Modifier.weight(1f))
            button()
        }
    }
}

/** A small round plus, for a row that has no room for words. */
@Composable
private fun PlusPill(says: String, enabled: Boolean, onClick: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).clickable(enabled = enabled, role = Role.Button, onClick = onClick).semantics { contentDescription = says },
    contentAlignment = Alignment.Center,
) {
    OnCard {
        Box(Modifier.size(34.dp).background(Theme.card.surface, CircleShape).border(1.dp, Theme.card.line, CircleShape).alpha(if (enabled) 1f else 0.7f), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.plus), null, Modifier.size(20.dp), tint = Theme.colors.ink)
        }
    }
}

/** Google asks for this line wherever its results show. */
@Composable
internal fun GoogleCredit(books: List<FoundBook>) {
    if (books.any { it.googleBooksId != null }) Text("Some results powered by Google.", color = Theme.colors.inkMuted, style = Theme.footnote)
}

@Composable
internal fun AuthorLine(author: Author, open: () -> Unit) = OpenRow(author.name, listOf(AuthorSearch.line(author)), open) { Avatar(author.photoUrl, author.name, Modifier.size(COVER)) }

@Composable
internal fun SeriesLine(series: ComicSeries, open: () -> Unit) = OpenRow(series.name, listOf(Comics.seriesLine(series)), open)

@Composable
internal fun IssueLine(issue: ComicIssue, inTrade: String? = null, open: () -> Unit) =
    OpenRow(issue.title, issue.facts, open, strong = inTrade?.let { "In your $it" }) { Cover(issue.title, emptyList(), issue.coverUrl) }

/** Its series, and when it came out. */
internal val ComicIssue.facts: List<String> get() = listOfNotNull(seriesName, storeDate ?: publishedYear?.toString())

internal val SearchPlace.icon: Int
    get() = when (this) {
        SearchPlace.Import -> R.drawable.download
        SearchPlace.Discover -> R.drawable.discover
        SearchPlace.Awards -> R.drawable.trophy
    }
