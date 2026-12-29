package live.bookworms.app.design

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import live.bookworms.rules.BookSeries
import live.bookworms.rules.SeriesSearch

/**
 * A series as its first books one behind the other, the first in front (SeriesStack on the iPhone).
 * Half as wide again as a [cover]. The words beside it say what it is.
 */
@Composable
fun SeriesStack(name: String, books: List<BookSeries.Cover>, cover: Dp, modifier: Modifier = Modifier) {
    val covers = books.ifEmpty { listOf(BookSeries.Cover(name)) }.take(SeriesSearch.COVERS)
    Box(modifier.width(cover * 1.5f).clearAndSetSemantics {}, contentAlignment = Alignment.CenterStart) {
        covers.forEachIndexed { at, book ->
            BookCover(
                book.title, book.authors.firstOrNull(), book.coverUrl,
                Modifier.offset(x = cover / 4 * at).zIndex(-at.toFloat()).scale(1 - 0.05f * at).width(cover), small = cover <= 48.dp,
            )
        }
    }
}
