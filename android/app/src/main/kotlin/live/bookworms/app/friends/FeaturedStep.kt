package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.map
import live.bookworms.app.book.Heading
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PickField
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.BookPicker
import live.bookworms.app.library.WhenSlow
import live.bookworms.rules.ProfileShowcase
import live.bookworms.rules.Words


/** One of your reviews and one of your shelves (the featured editor on the iPhone). */
@Composable
internal fun FeaturedStep(parts: PageParts, close: () -> Unit) = StepSheet(PageStep.Featured, parts.your, parts.notes, close) { page ->
    val books by parts.shelf.books.collectAsStateWithLifecycle()
    val shelves by parts.mine.all.collectAsStateWithLifecycle()
    var tries by remember { mutableIntStateOf(0) }
    var asking by remember { mutableStateOf(true) }
    LaunchedEffect(tries) {
        asking = true
        if (parts.shelf.books.value == null) parts.shelf.refresh()
        if (parts.mine.all.value == null) parts.mine.refresh()
        asking = false
    }
    val rows = books
    val made = shelves
    if (rows == null || made == null) {
        if (asking) {
            WhenSlow { Waiting("Loading your books") }
        } else {
            Hint("Couldn't load your books. Check your connection and try again.")
            SmallPill("Try again", { tries++ })
        }
        return@StepSheet
    }
    val reviewed = remember(rows) { rows.reviewed() }
    FormPart("One review you're proud of, shown on your page. People who can see your library see it.") {
        Heading("Featured review")
        // One you deleted since is on nobody's page.
        val picked = reviewed.find { it.id == page.now.reviewId }
        var picking by rememberSaveable { mutableStateOf(false) }
        when {
            picked != null -> Review(picked, page.still) { page.change { it.copy(reviewId = null) } }
            reviewed.isEmpty() -> Hint("Write a review on any book's page and you can feature it here.")
            else -> SmallPill("Pick one of your reviews", { picking = true }, enabled = page.still)
        }
        if (picking) BookPicker("Feature a review", reviewed, { row -> page.change { it.copy(reviewId = row.id) } }) { picking = false }
    }
    FormPart("One of your shelves, covers out, on your page. People who can see your library see it.", page.wrong) {
        Heading("Featured shelf")
        if (made.isEmpty()) {
            Hint("Make a shelf in your Library and you can feature it here.")
        } else {
            PickField("Shelf", listOf("None") + made.map { "${it.name} · ${Words.counted(it.books.size, "book")}" }, made.indexOfFirst { it.id == page.now.shelfId } + 1) { at -> page.change { it.copy(shelfId = made.getOrNull(at - 1)?.id) } }
        }
    }
}

/** The beginning of one of your reviews, and the way to take it off. */
@Composable
private fun Review(row: ShelfRow, enabled: Boolean, off: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, Modifier.width(48.dp).clearAndSetSemantics {}, small = true)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(row.book.title, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
            row.rating?.let { Stars(it, Modifier.semantics { contentDescription = Words.formatStars(it) }, size = 14.dp) }
            Text(ProfileShowcase.excerpt(row.review.orEmpty(), FIRST_WORDS).text, maxLines = 3, overflow = TextOverflow.Ellipsis, color = Theme.colors.inkMuted, style = Theme.callout)
            TextButton("Remove", off, enabled = enabled, color = Theme.colors.danger, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        }
    }
}

private const val FIRST_WORDS = 160
