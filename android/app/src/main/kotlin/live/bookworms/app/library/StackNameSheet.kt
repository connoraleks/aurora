package live.bookworms.app.library

import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.Words

/** A new name for one of your stacks. It goes on when the phone turns. */
@Composable
internal fun StackNameSheet(stackId: String, name: String, stacks: StackStore, close: () -> Unit) {
    val start = remember { name }
    val typed = rememberTextFieldState(start)
    /** What was too long. It's told until you change it. */
    var tried by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("stack $stackId")
    val unsaved = typed.text.toString() != start
    val length = typed.text.trim().length
    val wrong = if (length > StackStore.LONGEST && tried == typed.text.toString()) "That's ${Words.counted(length, "character")}. A name can have ${StackStore.LONGEST}." else null

    fun submit() {
        tried = typed.text.toString().takeIf { length > StackStore.LONGEST }
        if (tried == null) saving.run { stacks.rename(stackId, typed.text.toString()) }
    }

    AppSheet(
        "Rename stack",
        close = {
            saving.left(stacks.notes::show)
            close()
        },
        unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, run = ::submit),
    ) {
        FormPart("Leave it empty to name the stack after its series or author.", wrong ?: (saving.answer as? Outcome.Failed)?.words) {
            GlassField(typed, "Name", wrong = wrong != null, keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Done), onSubmit = ::submit)
        }
    }
}
