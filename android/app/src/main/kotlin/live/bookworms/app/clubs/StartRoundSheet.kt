package live.bookworms.app.clubs

import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import live.bookworms.app.data.RoundsBackend
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.NumberStepper
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome

/** A new round, with these [books] from the wishlists in it (StartRoundSheet on the iPhone). */
@Composable
internal fun StartRoundSheet(model: VoteModel, books: List<String>, close: () -> Unit) {
    val title = rememberTextFieldState()
    var each by rememberSaveable { mutableStateOf<Int?>(2) }
    val saving = rememberSaving("start a round")
    val long = title.tooLong(RoundsBackend.LONGEST_TITLE)
    val most = 1..RoundsBackend.MOST_EACH
    AppSheet(
        "Start a round",
        close = {
            saving.left { model.notes.show(it) }
            close()
        },
        unsaved = title.text.isNotBlank(), done = saving.done(unsaved = false),
        action = SheetAction("Start", saving.busy, long == null && each.let { it != null && it in most }) { each?.let { saving.run { model.start("${title.text}", it, books) } } },
    ) {
        FormPart(wrong = long) { GlassField(title, "Round name (optional)", wrong = long != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done)) }
        NumberStepper("Nominations each", each, most) { each = it }
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {}
    }
}
