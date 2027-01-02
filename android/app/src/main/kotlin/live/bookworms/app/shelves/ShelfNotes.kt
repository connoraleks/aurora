package live.bookworms.app.shelves

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import live.bookworms.app.auth.takesFocus
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.staysWhileWriting
import live.bookworms.app.friends.words
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Meetings
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves

/** How many letters before the end they're counted. */
private const val NEAR = 60

/**
 * The note on a book of your shelf while you write it. The page holds it, so it's still there when the
 * book moves and when the page is asked for again. There's one at a time.
 */
internal class NoteDraft(val text: TextFieldState, val saving: Saving, about: MutableState<String?>, start: MutableState<String>) {
    /** Whose note it is. */
    var copyId by about
        private set
    private var was by start

    val changed get() = text.words != was

    /** Leaving would lose it. One that's on its way goes on. */
    fun waits(copyId: String?) = copyId != null && copyId == this.copyId && !saving.busy && changed

    fun open(entry: SharedShelf.Entry) {
        saving.told()
        copyId = entry.copyId
        was = entry.note.orEmpty()
        text.setTextAndPlaceCursorAtEnd(was)
    }

    fun close() {
        saving.told()
        copyId = null
        text.clearText()
    }
}

/** The one of this page, about the shelf [id]. */
@Composable
internal fun rememberNoteDraft(id: String): NoteDraft {
    val text = rememberTextFieldState()
    val saving = rememberSaving("a note on $id")
    val about = rememberSaveable { mutableStateOf<String?>(null) }
    val start = rememberSaveable { mutableStateOf("") }
    val draft = remember(text, saving) { NoteDraft(text, saving, about, start) }
    LaunchedEffect(saving.answer) { if (saving.answer == Outcome.Saved) draft.close() }
    return draft
}

/** The box for it, under the book called [title] (ShelfNoteEditor on the iPhone). Saved empty it takes the note off. What's too long is pointed out, and kept. */
@Composable
internal fun NoteBox(draft: NoteDraft, title: String, save: suspend (words: String) -> Outcome) {
    val words = draft.text.words
    val long = Meetings.tooLong(words, SharedShelves.NOTE)
    val busy = draft.saving.busy
    Box(Modifier.staysWhileWriting()) {
        FormPart(wrong = long ?: (draft.saving.answer as? Outcome.Failed)?.words) {
            GlassField(draft.text, "Why it's on this shelf", Modifier.takesFocus(), name = "Note on $title", lines = 5, least = 2, enabled = !busy, wrong = long != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                SmallPill(if (busy) "Saving…" else "Save", { if (draft.changed) draft.saving.run { save(words) } else draft.close() }, enabled = !busy && long == null, strong = true)
                SmallPill("Cancel", draft::close, enabled = !busy)
                if (words.length > SharedShelves.NOTE - NEAR) Text("${words.length}/${SharedShelves.NOTE}", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
            }
        }
    }
}
