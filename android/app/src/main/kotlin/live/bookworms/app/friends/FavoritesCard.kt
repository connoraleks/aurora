package live.bookworms.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import live.bookworms.app.book.Tag
import live.bookworms.app.design.CoverGrid
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.pictureCircle
import live.bookworms.rules.FavoriteBooks
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.WordFilter

private const val TO_AUTHOR = "open this author's books"

/**
 * The authors they love as portraits or as their own books by them, series as stacks of those, and what
 * they have no book of as a name; then the genres (FavoritesPanelView on the iPhone). [series] leads to
 * one's books, where those are on the page. You can [change] your own, and with none yet it says what they're for.
 */
@Composable
internal fun FavoritesCard(books: FavoriteBooks, genres: List<String>, covers: Boolean, photos: AuthorPhotos, author: (String) -> Unit, series: ((key: String) -> Unit)?, change: (() -> Unit)?) {
    val shown = { name: String -> WordFilter.shown(name, covers) }
    val groups = buildList<@Composable () -> Unit> {
        if (books.authors.isNotEmpty()) add { Authors(books.authors, shown, photos, author) }
        if (books.series.isNotEmpty()) add { CoverGrid(books.series, 250.dp, { it.name }, gap = 16.dp) { SeriesRow(it, shown(it.name), series) } }
        if (books.otherAuthors.isNotEmpty() || books.otherSeries.isNotEmpty()) add {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                if (books.otherAuthors.isNotEmpty()) OtherAuthors(if (books.authors.isEmpty()) "Authors" else "Also", books.otherAuthors, shown, author)
                if (books.otherSeries.isNotEmpty()) OtherSeries(books.otherSeries.map(shown))
            }
        }
        if (genres.isNotEmpty()) add { genres.joinToString(transform = shown).let { Hint(it, Modifier.clearAndSetSemantics { contentDescription = "Favorite genres: $it" }) } }
    }
    TitledCard("Favorites", end = change?.let { { Change("favorites", it, if (groups.isEmpty()) "Add" else "Change") } }) {
        if (groups.isEmpty()) Hint("The authors, series and genres you love. You can also answer a few questions, feature a review or a shelf, and put it all in your own order.")
        groups.forEachIndexed { i, group ->
            if (i > 0) RowDivider()
            group()
        }
    }
}

@Composable
private fun Authors(authors: List<FavoriteBooks.Stack>, shown: (String) -> String, photos: AuthorPhotos, open: (String) -> Unit) {
    val names = authors.map { it.name }
    val known by photos.known.collectAsStateWithLifecycle()
    var asked by remember(names) { mutableStateOf(false) }
    LaunchedEffect(names) {
        photos.look(names)
        asked = true
    }
    CoverGrid(authors, if (Theme.largeText) 1_000.dp else 89.dp, { it.name }, gap = 12.dp) { author ->
        CoverTap("${shown(author.name)}, ${author.detail}", { open(author.name) }, Modifier.fillMaxWidth(), tap = TO_AUTHOR) {
            Portrait(author.books, known[author.name], waits = !asked && author.name !in known)
            Text(shown(author.name), Modifier.padding(top = 8.dp), style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Text(author.detail, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
}

/** Their photo, or the books by them where there's none. Both are as high, so a row with some of each lines up. */
@Composable
private fun Portrait(books: List<SpaceBook>, photo: String?, waits: Boolean) = BoxWithConstraints {
    // Smaller where a column can't hold four books at full size.
    val fits = maxWidth >= 98.dp
    val cover = if (fits) 56.dp else 48.dp
    var failed by remember(photo) { mutableStateOf(false) }
    if (!waits && (photo == null || failed)) {
        CoverStack(books, cover, if (fits) 14.dp else 12.dp)
    } else {
        Box(Modifier.size(cover * 1.5f).pictureCircle().background(Theme.colors.accentSoft)) {
            // A tall one is cut at the bottom: the face is near the top.
            if (photo != null) AsyncImage(photo, null, Modifier.fillMaxSize(), alignment = Alignment.TopCenter, contentScale = ContentScale.Crop, onError = { failed = true })
        }
    }
}

/** Books leaning on each other, the first in front, [step] of each showing past the one before it. What stands beside them says what they are. */
@Composable
private fun CoverStack(books: List<SpaceBook>, cover: Dp, step: Dp) = Box(Modifier.width(cover + step * (books.size - 1)).clearAndSetSemantics {}) {
    for ((i, book) in books.withIndex().reversed()) Lit(book, Modifier.offset(x = step * i).width(cover), if (i == 0) 1f else 0.4f)
}

@Composable
private fun SeriesRow(series: FavoriteBooks.Stack, name: String, open: ((key: String) -> Unit)?) {
    val says = "Series: $name, ${series.detail}"
    val key = series.key
    val row = @Composable {
        val stack = @Composable { CoverStack(series.books, 46.dp, if (series.books.size > 3) 22.dp else 28.dp) }
        val words = @Composable { modifier: Modifier ->
            Column(modifier, Arrangement.spacedBy(2.dp)) {
                Overline("Series", Theme.colors.accent)
                Text(name, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
                Text(series.detail, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
        if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            stack()
            words(Modifier)
        } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            stack()
            words(Modifier.weight(1f))
        }
    }
    if (open != null && key != null) CoverTap(says, { open(key) }, Modifier.fillMaxWidth(), tap = "open this series", content = row)
    else Box(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = says }) { row() }
}

@Composable
private fun OtherAuthors(title: String, names: List<String>, shown: (String) -> String, open: (String) -> Unit) = Column {
    Overline(title, Theme.colors.accent)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (name in names) Box(Modifier.defaultMinSize(48.dp, 48.dp).clickable(onClickLabel = TO_AUTHOR, role = Role.Button) { open(name) }, Alignment.Center) { Tag(shown(name)) }
    }
}

@Composable
private fun OtherSeries(names: List<String>) = Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Series: ${names.joinToString()}" }, Arrangement.spacedBy(8.dp)) {
    Overline("Series", Theme.colors.accent)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { for (name in names) Tag(name) }
}
