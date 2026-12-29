package live.bookworms.app.library

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Segments
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.FoundBook

private val PLACES = listOf("reading" to "Reading", "want_to_read" to "Want to read", "finished" to "Finished")

/** A book no search finds, by its [title] and author (BookSearchSheet's "by hand" on the iPhone). */
@Composable
fun AddByHand(title: String, adding: Adding, notes: Notes, close: () -> Unit) {
    val name = rememberTextFieldState(title)
    val author = rememberTextFieldState()
    var status by rememberSaveable { mutableStateOf("reading") }
    val saving = rememberSaving("by hand")
    val unsaved = name.text.toString() != title || author.text.isNotEmpty()
    AppSheet(
        "Add a book",
        close = {
            saving.left(notes::show)
            close()
        },
        unsaved = unsaved, done = saving.done(unsaved),
    ) {
        FormPart {
            GlassField(name, "Title", keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Next))
            GlassField(author, "Author", keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Done))
        }
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            Segments("Status", PLACES, PLACES.first { it.first == status }, { it.second }) { status = it.first }
        }
        PillButton("Add to my library", {
            val book = FoundBook(name.text.trim().toString(), authors = listOf(author.text.trim().toString()).filter { it.isNotEmpty() })
            saving.run { adding.add(book, status, tell = true) }
        }, Modifier.fillMaxWidth(), enabled = name.text.isNotBlank(), working = saving.busy)
    }
}
