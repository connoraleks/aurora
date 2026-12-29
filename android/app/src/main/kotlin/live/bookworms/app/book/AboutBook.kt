package live.bookworms.app.book

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRatings
import live.bookworms.app.data.Collects
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Fold
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.rules.BookWords
import live.bookworms.rules.Comics
import live.bookworms.rules.Series
import live.bookworms.rules.Words

/** A card of a book's page, with its [title]. */
@Composable
internal fun BookCard(title: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) = GlassPanel(modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(title, Modifier.semantics { heading() }, style = Theme.display(20))
        content()
    }
}

/** Which parts of a book's page are open. The page keeps them, so they stay as they are when it's turned or folded. */
internal class Folds(val summary: Boolean, val readers: Boolean, val turnSummary: () -> Unit, val turnReaders: () -> Unit)

/** Whether there's anything to say about the book but its series. */
internal val BookState.hasAbout: Boolean
    get() = ratings?.isEmpty == false || details?.run { !description.isNullOrEmpty() || (pageCount ?: 0) > 0 || publishedYear != null || (audioSeconds ?: 0) > 0 } == true

/** What the book is about, its series, and what readers say. [readers] goes on the ratings, which the page scrolls to. */
@Composable
internal fun AboutBook(state: BookState, folds: Folds, modifier: Modifier = Modifier, readers: Modifier = Modifier) {
    if (!state.hasAbout) {
        val lines = seriesLine(state) != null || state.collects != null
        if (lines) Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) { Belongs(state) }
        return
    }
    BookCard("About this book", modifier) {
        val summary = state.details?.description.orEmpty()
        if (summary.isEmpty()) Text("No description for this one yet.", color = Theme.colors.inkMuted, style = Theme.footnote) else Summary(summary, state.details!!, folds)
        Belongs(state)
        state.ratings?.takeIf { !it.isEmpty }?.let { Readers(it, folds, readers) }
    }
}

@Composable
private fun Summary(words: String, details: BookDetails, folds: Folds) {
    // Only the page knows, for its width. The next frame has the button.
    var long by rememberSaveable(words) { mutableStateOf(false) }
    Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(words, color = Theme.colors.inkMuted, style = Theme.callout, maxLines = if (folds.summary) Int.MAX_VALUE else 4, overflow = TextOverflow.Ellipsis, onTextLayout = { long = if (folds.summary) it.lineCount > 4 else it.isLineEllipsized(it.lineCount - 1) })
        val credit = credit(details)
        if (long || credit != null) {
            Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                if (long) TextButton(if (folds.summary) "Show less" else "Read more", folds.turnSummary, Modifier.reaching(), color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                if (credit != null) Text(credit, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
    }
}

@Composable
private fun credit(details: BookDetails): AnnotatedString? {
    val source = when (details.descriptionSource) {
        "open_library" -> "Open Library"
        "google_books" -> "Google Books"
        else -> return null
    }
    return linked("From ", source, details.descriptionUrl)
}

/** [name] leads to [url], when that's a safe address. */
@Composable
private fun linked(before: String, name: String, url: String?, ink: Color = Theme.colors.inkMuted): AnnotatedString = buildAnnotatedString {
    append(before)
    if (url?.startsWith("https://") == true) {
        withLink(LinkAnnotation.Url(url, TextLinkStyles(SpanStyle(color = ink, textDecoration = TextDecoration.Underline)))) { append(name) }
    } else {
        append(name)
    }
}

// What it belongs to

private fun seriesLine(state: BookState): String? = state.book?.run { Series.line(seriesName, seriesPosition, seriesCount) }

private val slug = Regex("^[a-z0-9-]+$")

/** Its series, and the issues a collected edition holds. */
@Composable
private fun Belongs(state: BookState) {
    seriesLine(state)?.let { line ->
        val address = state.book?.seriesSlug?.takeIf(slug::matches)?.let { "https://hardcover.app/series/$it" }
        Text(if (address == null) AnnotatedString(line) else linked("$line · ", "Hardcover", address), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    state.collects?.let { Issues(it) }
}

@Composable
private fun Issues(collects: Collects) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text("Collects ${collects.label}", color = Theme.colors.inkMuted, style = Theme.footnote)
        Comics.collectsReadLine(collects.read, collects.total)?.let { Text(it, style = Theme.footnote) }
        // Their list may be used as long as they're named.
        collects.gcdId?.takeIf { id -> id.isNotEmpty() && id.all { it in '0'..'9' } }?.let { Text(linked("Issue list from the ", "Grand Comics Database", "https://www.comics.org/issue/$it/"), color = Theme.colors.inkMuted, style = Theme.footnote) }
    }
}

// What readers say

private val paces = mapOf("slow" to "slow-paced", "medium" to "medium-paced", "fast" to "fast-paced")

/** One line of ratings, which opens to every source beside each other. */
@Composable
private fun Readers(ratings: BookRatings, folds: Folds, modifier: Modifier) {
    val chips = BookWords.ratingChips(ratings.rated())
    val colors = Theme.colors
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        RowDivider()
        val says = "What readers say" + if (chips.isEmpty()) "" else chips.joinToString(prefix = ": ") { (stars, source) -> "$stars stars on $source" }
        Fold(folds.readers, folds.turnReaders, says = says) {
            Row(Modifier.clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (chips.isEmpty()) {
                    Text("What readers say", Modifier.weight(1f), color = colors.inkMuted, style = Theme.callout)
                } else {
                    FlowRow(Modifier.weight(1f, fill = false), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        for ((stars, source) in chips) {
                            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text("★", Modifier.alignByBaseline(), color = colors.accent, style = Theme.footnote)
                                Text(stars, Modifier.alignByBaseline(), style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                                Text(source, Modifier.alignByBaseline(), color = colors.inkMuted, style = Theme.footnote)
                            }
                        }
                    }
                }
                Chevron(folds.readers)
            }
        }
        if (folds.readers) Sources(ratings)
        ratings.bookWorms?.let { ours ->
            val words = ours.moods + listOfNotNull(paces[ours.pace])
            if (words.isNotEmpty()) Text("Book Worms readers call it ${words.joinToString()}.", color = colors.inkMuted, style = Theme.footnote)
        }
        if (folds.readers) {
            val want = ratings.openLibrary?.takeIf { it.count > 0 }?.wantToRead ?: 0
            val credits = listOfNotNull(
                if (want > 0) "${Words.formatCount(want)} want to read it on Open Library." else null,
                if (ratings.google != null) "Google rating powered by Google." else null,
            )
            if (credits.isNotEmpty()) Text(credits.joinToString(" "), color = colors.inkMuted, style = Theme.footnote)
        }
    }
}

@Composable
private fun Sources(ratings: BookRatings) {
    val sources = listOfNotNull<@Composable (Modifier) -> Unit>(
        ratings.bookWorms?.let { ours ->
            {
                val average = ours.average
                if (average != null) Source(BookWords.stars(average), true, "Book Worms", Words.counted(ours.ratingsCount, "rating"), null, it)
                else Source("${ours.readers}", false, "Book Worms", if (ours.readers == 1) "reader" else "readers", null, it)
            }
        },
        ratings.openLibrary?.let { theirs ->
            {
                if (theirs.count > 0) Source(BookWords.stars(theirs.average), true, "Open Library", Words.counted(theirs.count, "rating"), theirs.url, it)
                else Source(BookWords.compactCount(theirs.wantToRead ?: 0), false, "Open Library", "want to read it", theirs.url, it)
            }
        },
        ratings.google?.let { theirs -> { Source(BookWords.stars(theirs.average), true, "Google Books", Words.counted(theirs.count, "rating"), theirs.url, it) } },
    )
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) { for (source in sources) source(Modifier) }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { for (source in sources) source(Modifier.weight(1f)) }
    }
}

@Composable
private fun Source(value: String, star: Boolean, name: String, note: String, url: String?, modifier: Modifier) {
    Column(modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(value, Modifier.alignByBaseline(), maxLines = 1, style = Theme.display(24))
            if (star) Text("★", Modifier.alignByBaseline().clearAndSetSemantics {}, color = Theme.colors.accent, style = Theme.callout)
        }
        Text(linked("", name, url, Theme.colors.ink), style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        Text(note, Modifier.padding(bottom = 2.dp), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
