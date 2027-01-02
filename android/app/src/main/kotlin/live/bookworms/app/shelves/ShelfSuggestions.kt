package live.bookworms.app.shelves

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.Count
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.library.Held
import live.bookworms.app.library.Outcome
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** The books friends think belong on your shelf (ShelfSuggestionsCard on the iPhone). A no tells nobody. */
@Composable
internal fun ShelfSuggestions(shelf: SharedShelf, model: ShelfPageModel, covers: Boolean, doors: PeopleDoors) {
    val saving = rememberSaving("suggestions for ${shelf.id}")
    /** The one that's being put on the shelf. */
    var adding by rememberSaveable { mutableStateOf<String?>(null) }
    if (shelf.suggestions.isNotEmpty()) TitledCard("Suggested by friends", end = { Count(shelf.suggestions.size, "suggested by friends") }) {
        Lines(shelf.suggestions, { it.id }) { its ->
            Suggested(its, covers, !saving.busy, saving.busy && adding == its.id, { doors.book(its.book.id) }) { add ->
                adding = its.id.takeIf { add }
                saving.run { model.decide(its.id, add).also { if (add && it == Outcome.Saved) model.notes.show("${its.book.title} is on the shelf.") } }
            }
        }
    }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

@Composable
private fun Suggested(its: SharedShelf.Suggested, covers: Boolean, free: Boolean, adding: Boolean, open: () -> Unit, decide: (add: Boolean) -> Unit) = Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    val book = its.book
    // The words beside it lead to the same page.
    Held(book, Modifier.clearAndSetSemantics {}) { hold -> Box(Modifier.combinedClickable(onLongClick = hold?.act, onClick = open)) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(40.dp), small = true) } }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            buildAnnotatedString {
                val strong = SpanStyle(Theme.colors.ink, fontWeight = FontWeight.SemiBold)
                withStyle(strong) { append(its.from?.let { Words.firstName(it.displayName) } ?: "A friend") }
                append(" thinks ")
                withStyle(strong) { append(book.title) }
                append(" belongs here")
            },
            Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = open).heightIn(min = 48.dp), color = Theme.colors.inkMuted, style = Theme.callout,
        )
        its.note?.let { Hint("“${WordFilter.shown(it, covers)}”") }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            SmallPill(if (adding) "Adding…" else "Add to shelf", { decide(true) }, says = if (adding) null else "Add ${book.title} to this shelf", enabled = free, strong = true)
            SmallPill("Not this one", { decide(false) }, says = "Not this one: ${book.title}", enabled = free)
        }
    }
}
