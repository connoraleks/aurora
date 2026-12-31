package live.bookworms.app.shell

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.GlowArt
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.library.reading
import live.bookworms.app.library.upNext

/** So many glow along the foot, beside the one that leads. */
private const val ALONG = 6

/**
 * What lights Home and the Library in the app's own look: the book you're reading, with the others
 * and what's next along the foot (CurrentReadsBackdrop on the iPhone). Null when a theme of yours
 * lights every page alike, or nothing glows.
 */
@Composable
fun rememberCurrentReads(books: List<ShelfRow>?): GlowArt? {
    if (Theme.glow != null || Theme.dress.wash != null || Theme.look.backdropStyle == "plain") return null
    val reading = remember(books) { books.orEmpty().reading() }
    val lit = remember(books) { (reading.take(1) + (reading.drop(1) + books.orEmpty().upNext()).take(ALONG)).map { GlowBook(it.bookId, it.book.title, it.coverUrl) } }
    return rememberGlow(lit, led = reading.isNotEmpty())
}
