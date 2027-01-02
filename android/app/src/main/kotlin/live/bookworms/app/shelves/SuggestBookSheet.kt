package live.bookworms.app.shelves

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.withStyle
import live.bookworms.app.clubs.inClub
import live.bookworms.app.clubs.tooLong
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.PickBookSheet
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.PickedBook
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.Words

/** Finds a book, says why it belongs on a friend's [shelf], and sends it to them, who decide (SuggestBookSheet on the iPhone). [sent] once it's there. */
@Composable
internal fun SuggestBookSheet(shelf: SharedShelf, model: ShelfPageModel, pickers: Pickers, sent: () -> Unit, close: () -> Unit) {
    val first = Words.firstName(shelf.owner.displayName)
    val why = rememberTextFieldState()
    val saving = rememberSaving("suggest for ${shelf.id}")
    val long = why.tooLong(SharedShelves.NOTE)
    val intro = @Composable {
        Text(
            buildAnnotatedString {
                append("For $first's shelf, ")
                withStyle(SpanStyle(Theme.colors.ink, fontWeight = FontWeight.Medium)) { append(shelf.name) }
                append(". $first decides whether it goes on.")
            },
            color = Theme.colors.inkMuted, style = Theme.callout,
        )
    }
    PickBookSheet("Suggest a book", "Search for a book to suggest", pickers, saving, model.notes::show, close, unsaved = why.text.isNotBlank(), first = intro) { picked ->
        LaunchedEffect(picked) { if (!saving.busy) saving.told() }
        intro()
        PickedBook(picked)
        FormPart(wrong = long ?: (saving.answer as? Outcome.Failed)?.words) { GlassField(why, "Why it belongs (optional)", lines = 6, wrong = long != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences)) }
        PillButton("Send to $first", {
            saving.run {
                try {
                    model.suggest(pickers.adding.inClub(picked).id, "${why.text}").also { if (it == Outcome.Saved) sent() }
                } catch (e: BackendError) {
                    Outcome.Failed("Couldn't send your suggestion. Try again.".unlessOffline(e))
                }
            }
        }, Modifier.fillMaxWidth(), enabled = long == null, working = saving.busy)
    }
}
