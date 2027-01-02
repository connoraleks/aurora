package live.bookworms.app.design

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import live.bookworms.app.auth.takesFocus
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Discussion
import live.bookworms.rules.Words

/**
 * A sheet for the [words] of a comment or a message, which were [before] and can have the [most] characters.
 * What's [over] the box says what it's on. It goes once they're saved, and else keeps all you typed.
 * [tell] hears what fails after it's gone.
 */
@Composable
internal fun WordsSheet(
    title: String, action: String, name: String, words: TextFieldState, before: String, send: suspend (String) -> Outcome, tell: (String) -> Unit, close: () -> Unit,
    over: (@Composable () -> Unit)? = null, box: String, focused: Boolean = false, most: Int = Discussion.MOST, under: (@Composable () -> Unit)? = null,
) {
    val saving = rememberSaving(name)
    val text = words.text.toString()
    val changed = text.trim() != before.trim()
    val length = Words.length(text.trim())
    AppSheet(
        title,
        close = {
            saving.left(tell)
            close()
        },
        unsaved = changed, done = saving.done(changed), action = SheetAction(action, saving.busy, changed && text.isNotBlank() && length <= most) { saving.run { send(text) } },
    ) {
        over?.invoke()
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            GlassField(words, box, if (focused) Modifier.takesFocus() else Modifier, name = box, lines = 12, least = 4, wrong = length > most, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            if (length > most - NEAR) Text("${Words.formatCount(length)} / ${Words.formatCount(most)}", Modifier.fillMaxWidth(), color = if (length > most) Theme.colors.danger else Theme.colors.inkMuted, textAlign = TextAlign.End, style = Theme.footnote)
        }
        under?.invoke()
    }
}

/** From how many characters before the most on they're counted. */
private const val NEAR = 200
