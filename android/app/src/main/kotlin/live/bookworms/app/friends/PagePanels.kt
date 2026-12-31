package live.bookworms.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.library.Held
import live.bookworms.rules.FeaturedReview
import live.bookworms.rules.FeaturedShelf
import live.bookworms.rules.ProfileShowcase
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.ThemeBook
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** From here on a page has room for things beside each other. */
internal val PageWide = 600.dp

/** A cover on somebody's page: it opens the book, and held it has the menu of your own copy. [says] is all of it, with what belongs to it in [content]. */
@Composable
internal fun PageCover(book: SpaceBook, open: (bookId: String) -> Unit, modifier: Modifier = Modifier, says: String = book.title, content: @Composable () -> Unit = { Lit(book) }) =
    Held(book.id, modifier) { hold -> CoverTap(says, { open(book.id) }, hold = hold, content = content) }

/** A book of theirs as it stands on a shelf. */
@Composable
internal fun Lit(book: SpaceBook, modifier: Modifier = Modifier, shadow: Float = 1f) = BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, modifier, lit = true, shadow = shadow)

/** The one book that sums them up, and why (ThemeBookView on the iPhone). */
@Composable
internal fun ThemeBookCard(theirs: ThemeBook, covers: Boolean, open: (bookId: String) -> Unit) {
    val book = theirs.book
    val note = theirs.note?.let { "“${WordFilter.shown(it, covers)}”" }
    val authors = book.authors.joinToString().ifEmpty { null }
    PageCover(book, open, says = listOfNotNull("Theme book: ${listOfNotNull(book.title, authors).joinToString(" by ")}", note).joinToString(". ")) {
        GlassPanel(Modifier.fillMaxWidth(), padding = 14.dp) {
            BesideCover(book, 48.dp) {
                Overline("Theme book", Theme.colors.accent)
                Text(book.title, maxLines = if (Theme.largeText) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(18))
                if (authors != null) Text(authors, color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout)
                if (note != null) Text(note, style = Theme.callout)
            }
        }
    }
}

/** What's said of a book beside its cover, or under it in large text. */
@Composable
internal fun BesideCover(book: SpaceBook, cover: Dp, words: @Composable () -> Unit) = BesideCover({ Lit(book, Modifier.width(cover)) }, words)

@Composable
private fun BesideCover(cover: @Composable () -> Unit, words: @Composable () -> Unit) {
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            cover()
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { words() }
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            cover()
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { words() }
        }
    }
}

/** Four beside each other, all eight on a wide page. */
@Composable
internal fun <T> Eight(all: List<T>, name: (T) -> Any, item: @Composable (T) -> Unit) = EvenGrid(all, { if (it >= PageWide) 8 else 4 }, name, under = 14.dp, item = item)

/** "Ana's Top 8", each with its place on a corner (TopEightView). */
@Composable
internal fun TopEight(books: List<SpaceBook>, whose: String, open: (bookId: String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    PageTitle("$whose Top 8")
    Eight(books.withIndex().toList(), { it.value.id }) { (i, book) ->
        PageCover(book, open, says = "Number ${i + 1}: ${book.title}") {
            Box {
                Lit(book, Modifier.fillMaxWidth())
                Box(Modifier.offset((-6).dp, (-6).dp).size(24.dp).background(Theme.colors.accent, CircleShape), Alignment.Center) {
                    // As large as its circle, whatever the phone's text is.
                    val size = with(LocalDensity.current) { 12.dp.toSp() }
                    Text("${i + 1}", color = Theme.colors.accentInk, style = Theme.footnote.copy(fontSize = size, lineHeight = size, fontWeight = FontWeight.Bold))
                }
            }
        }
    }
}

/** The questions they answered: one under another, or side by side and equally high on a [wide] page (PromptsPanelView). */
@Composable
internal fun Answers(prompts: List<PromptAnswer>, covers: Boolean, wide: Boolean) {
    val card = @Composable { prompt: PromptAnswer, modifier: Modifier ->
        GlassPanel(modifier) {
            Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp)) {
                Overline(prompt.prompt.label, Theme.colors.accent)
                Text(WordFilter.shown(prompt.answer, covers), style = Theme.display(18))
            }
        }
    }
    val gap = Arrangement.spacedBy(12.dp)
    if (wide) Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), gap) { for (prompt in prompts) card(prompt, Modifier.weight(1f).fillMaxHeight()) }
    else Column(verticalArrangement = gap) { for (prompt in prompts) card(prompt, Modifier.fillMaxWidth()) }
}

/** One review they're proud of. Nothing of one with a spoiler shows before you ask for it (FeaturedReviewView). */
@Composable
internal fun FeaturedReviewCard(review: FeaturedReview, covers: Boolean, open: (bookId: String) -> Unit, report: (() -> Unit)?) = GlassPanel(Modifier.fillMaxWidth()) {
    val book = review.book
    // Another one waits again.
    var shown by rememberSaveable(book.id, review.review) { mutableStateOf(!review.spoilers) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        BesideCover({ PageCover(book, open, Modifier.width(64.dp)) }) {
            Overline("Featured review", Theme.colors.accent)
            Text(book.title, Modifier.semantics { heading() }, maxLines = if (Theme.largeText) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis, style = Theme.display(22))
            if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, style = Theme.callout)
            review.rating?.let { Stars(it, Modifier.semantics { contentDescription = Words.formatStars(it) }) }
        }
        val excerpt = ProfileShowcase.excerpt(review.review)
        if (shown) Text(WordFilter.shown(excerpt.text, covers))
        Column {
            if (!shown) CardAction("Contains spoilers. Show review") { shown = true } else if (excerpt.cut) CardAction("Read the full review") { open(book.id) }
            if (report != null) TextButton("Report review", report, style = Theme.footnote)
        }
    }
}

/** One of their shelves, the covers of its first books out. [all] opens the whole of it (FeaturedShelfView). [yours]: it's on your own page. */
@Composable
internal fun FeaturedShelfPart(shelf: FeaturedShelf, yours: Boolean, covers: Boolean, open: (bookId: String) -> Unit, all: (() -> Unit)?) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    PageTitle(WordFilter.shown(shelf.name, covers), end = all?.takeIf { shelf.count > 0 }?.let { { CardAction("See all ${Words.formatCount(shelf.count)}", onClick = it) } })
    shelf.description?.let { Hint(WordFilter.shown(it, covers)) }
    if (shelf.books.isEmpty()) Said(if (yours) "This shelf is empty. Add books to it in your Library." else "Nothing on this shelf yet.")
    else EvenGrid(shelf.books, { if (it >= 520.dp) 6 else 4 }, { it.id }, under = 14.dp, most = 140.dp) { PageCover(it, open) }
}
