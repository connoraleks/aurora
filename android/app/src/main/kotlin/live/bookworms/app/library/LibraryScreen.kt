package live.bookworms.app.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.CoverShape
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.Segments
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.PageTitle
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Percent
import live.bookworms.rules.SecondLine
import live.bookworms.rules.Words

/**
 * Your books, a shelf for each status, or [discover]: books for you, under the same head. A tap on
 * one [open]s its page, [find] leads to Search, and [import] to bringing books in from another app.
 * [checks] of those wait for you to look at. [toTop] goes up with each tap on the open tab,
 * which brings the page back to its top.
 */
@Composable
fun LibraryScreen(
    model: ShelfModel, discovering: Boolean, turn: (discovering: Boolean) -> Unit, find: () -> Unit, import: () -> Unit, checks: Int = 0, toTop: Int = 0,
    discover: @Composable (scroll: LazyListState, head: @Composable () -> Unit) -> Unit, open: (bookId: String) -> Unit,
) {
    // Each half keeps its place while the other one shows.
    val grid = rememberLazyGridState()
    val list = rememberLazyListState()
    val seen = remember { toTop }
    LaunchedEffect(toTop) { if (toTop != seen) if (discovering) list.animateScrollToItem(0) else grid.animateScrollToItem(0) }
    val head = @Composable { Head(discovering, turn, find) }
    if (discovering) return discover(list, head)

    BooksPage(model) { state, trying, again ->
        BoxWithConstraints {
            val room = LocalPageRoom.current
            val direction = LocalLayoutDirection.current
            val start = room.calculateStartPadding(direction)
            val end = room.calculateEndPadding(direction)
            val width = maxWidth - start - end
            LazyVerticalGrid(
                GridCells.Fixed(columns(width)), Modifier.fillMaxSize(), grid,
                contentPadding = PaddingValues(start, room.calculateTopPadding() + 20.dp, end, room.calculateBottomPadding() + 24.dp),
                horizontalArrangement = Arrangement.spacedBy(if (width < Wide) 14.dp else 16.dp),
            ) {
                line("title") { head() }
                if (checks > 0) line("checks") { ToCheck(checks, import) }
                when (state) {
                    ShelfState.Loading -> waiting()
                    is ShelfState.Books -> books(state, open)
                    ShelfState.Empty -> line("empty") {
                        Box(Modifier.padding(top = 16.dp)) {
                            EmptyNote("Your library is empty.", "Add what you're reading now, or bring in your history from Goodreads, StoryGraph, Hardcover or Audible. Kindle, library and paper books all count too; you log progress by hand.") {
                                PillButton("Add a book", find)
                                PillButton("Import your books", import, kind = PillKind.Secondary)
                            }
                        }
                    }
                    is ShelfState.Failed -> line("failed") { NoBooks(state.offline, trying, Modifier.padding(top = 8.dp), again) }
                }
            }
        }
    }
}

/** The Library's name, the way to add to it, and its two halves. */
@Composable
private fun Head(discovering: Boolean, turn: (Boolean) -> Unit, find: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        PageTitle("Library", Modifier.weight(1f))
        RoundButton(R.drawable.plus, "Add a book", find)
    }
    Segments("What the Library shows", listOf(false, true), discovering, { if (it) "Discover" else "My books" }, Modifier.widthIn(max = 420.dp), turn)
}

/** From here a row takes four. */
private val Wide = 440.dp

/** Three on a phone. On a wide screen four, and more once a cover would grow past its own size. */
private fun columns(width: Dp): Int = if (width < Wide) 3 else maxOf(4, (width / 150.dp).toInt())

/** Something as wide as the page. */
private fun LazyGridScope.line(key: String, content: @Composable () -> Unit) = item(key, { GridItemSpan(maxLineSpan) }, key) { content() }

/** Books of an import that were matched by title alone. */
@Composable
private fun ToCheck(count: Int, open: () -> Unit) {
    val shape = RoundedCornerShape(18.dp)
    GlassPanel(Modifier.padding(top = 14.dp).fillMaxWidth().clip(shape).clickable(role = Role.Button, onClick = open), corner = 18.dp, padding = 14.dp) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            TextIcon(R.drawable.info, 20.dp, Theme.colors.accent)
            Text(if (count == 1) "1 imported book to check" else "${Words.formatCount(count)} imported books to check", Modifier.weight(1f), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
            Chevron()
        }
    }
}

private fun LazyGridScope.books(now: ShelfState.Books, open: (String) -> Unit) {
    line("count") {
        Text(Words.counted(now.count, "book") + if (now.read > 0) ", ${Words.formatCount(now.read)} read" else "", Modifier.padding(top = 14.dp, bottom = 6.dp), color = Theme.colors.inkMuted)
    }
    now.old?.let { old ->
        line("old") { OutOfDate(old, Modifier.padding(bottom = 10.dp)) }
    }
    for (shelf in now.shelves) {
        item("shelf ${shelf.key}", { GridItemSpan(maxLineSpan) }, "shelf") { ShelfName(shelf) }
        items(shelf.books, { it.id }, contentType = { "book" }) { Standing(it) { open(it.bookId) } }
    }
}

@Composable
private fun ShelfName(shelf: Shelf) {
    Row(Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 12.dp).semantics(mergeDescendants = true) { heading() }, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(shelf.title, Modifier.weight(1f).alignByBaseline(), style = Theme.display(22))
        Text(Words.counted(shelf.books.size, "book"), Modifier.alignByBaseline(), color = Theme.colors.inkMuted, style = Theme.callout)
    }
}

/** A book on its shelf: its cover, and under it how far you are or your stars. */
@Composable
private fun Standing(row: ShelfRow, open: () -> Unit) {
    val author = row.book.authors.firstOrNull()
    val second = Bookcase.secondLine(row.status, row.percent, row.rating, author)
    val says = listOfNotNull(
        row.named,
        when (second) {
            is SecondLine.Progress -> Percent.text(second.percent)
            is SecondLine.Stars -> Words.formatStars(second.rating)
            is SecondLine.Text -> null // The author, who is on the cover.
        },
    ).joinToString()
    CoverButton(row, says, open) {
        Box(Modifier.fillMaxWidth().height(36.dp).padding(top = 9.dp)) {
            when (second) {
                is SecondLine.Progress -> ProgressLine(second.percent)
                is SecondLine.Stars -> Stars(second.rating)
                is SecondLine.Text -> {}
            }
        }
    }
}

/** Where books will stand. What this phone knows shows at once, so these only come when that takes a while. */
private fun LazyGridScope.waiting() {
    line("waiting") {
        WhenSlow {
            Row(
                Modifier.padding(top = 60.dp).clearAndSetSemantics { contentDescription = "Loading your library" },
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                repeat(3) { Box(Modifier.weight(1f).aspectRatio(2f / 3).background(Theme.card.surface, CoverShape)) }
            }
        }
    }
}
