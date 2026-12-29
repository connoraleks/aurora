package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.StarPicker
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Reviews
import live.bookworms.rules.Words

/**
 * Your stars, moods, pace and words for a book, with one Save (ReviewSheet on the iPhone).
 * [removeBook] is for somebody who never read it: the sheet goes, and the page asks.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReviewSheet(row: ShelfRow, actions: BookActions, close: () -> Unit, removeBook: (() -> Unit)?) {
    val start = remember { row }
    var stars by rememberSaveable { mutableStateOf(start.rating) }
    var moods by rememberSaveable { mutableStateOf(ArrayList(start.moods)) }
    var pace by rememberSaveable { mutableStateOf(start.pace) }
    var spoilers by rememberSaveable { mutableStateOf(start.reviewHasSpoilers) }
    val words = rememberTextFieldState(start.review.orEmpty())
    var asking by rememberSaveable { mutableStateOf(false) }
    var leaving by rememberSaveable { mutableStateOf(false) }
    var long by rememberSaveable { mutableStateOf(false) }
    val saving = viewModel(key = "review ${row.id}") { Saving() }
    val length = words.text.trim().length
    val failed = (saving.answer as? Outcome.Failed)?.words

    fun save() {
        val text = words.text.trim().toString()
        long = text.length > Reviews.MAX_LENGTH
        if (!long) saving.run { actions.saveReview(row, CopyChange.Review(stars, text, spoilers && text.isNotEmpty(), Reviews.MOODS.filter { it in moods }, pace)) }
    }

    AppSheet(
        row.book.title,
        close = {
            saving.left { actions.notes.show(it) }
            close()
            if (leaving) removeBook?.invoke()
        },
        unsaved = !leaving && words.text.toString() != start.review.orEmpty(), done = leaving || saving.answer == Outcome.Saved,
        action = SheetAction("Save", saving.busy, ::save),
    ) {
        FormPart(wrong = failed) {
            Heading("Rating")
            Beside(Modifier.fillMaxWidth()) {
                StarPicker(stars, "Rating") { stars = it }
                Text(stars?.let(Words::formatStars) ?: "Not rated", Modifier.clearAndSetSemantics {}, color = Theme.colors.inkMuted, style = Theme.callout)
            }
        }
        FormPart(if (moods.size < Reviews.MOST_MOODS) "Up to ${Reviews.MOST_MOODS}." else Reviews.MOODS_FULL) {
            Heading("Moods")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                for (mood in Reviews.MOODS) {
                    PickChip(mood, mood in moods, { moods = ArrayList(Reviews.toggle(moods, mood)) }, enabled = mood in moods || moods.size < Reviews.MOST_MOODS)
                }
            }
        }
        FormPart {
            Heading("Pace")
            Segments("Pace", listOf(null) + Reviews.PACES, pace, { it?.replaceFirstChar(Char::uppercaseChar) ?: "Not set" }) { pace = it }
        }
        FormPart(wrong = if (long && length > Reviews.MAX_LENGTH) "That's ${Words.counted(length, "character")}. A review can have ${Words.formatCount(Reviews.MAX_LENGTH)}." else null) {
            Heading("Review")
            GlassField(words, "What did you think?", name = "Review", lines = 12, wrong = long && length > Reviews.MAX_LENGTH, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            SwitchRow("Contains spoilers", null, spoilers, { spoilers = it })
        }
        if (start.rating != null || !start.review.isNullOrEmpty() || start.moods.isNotEmpty() || start.pace != null) {
            TextButton("Remove rating and review", { asking = true }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
        }
    }
    if (asking) {
        Question(
            "Remove your rating and review?", "Remove rating and review", { saving.run { actions.removeReview(row) } },
            message = "Your rating, moods, pace and review go. The book stays in your library unless you remove it too.",
            other = removeBook?.let { "Never read it? Remove the book" to { leaving = true } },
        ) { asking = false }
    }
}

/** Over a part of a form. */
@Composable
internal fun Heading(words: String) = Text(words, Modifier.semantics { heading() }, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
