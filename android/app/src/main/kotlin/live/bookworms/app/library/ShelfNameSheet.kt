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
import live.bookworms.app.book.Heading
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfName
import live.bookworms.rules.Words

/** As long as the database keeps one. */
private const val LONGEST = 300

/**
 * Names a new shelf, or changes the name and the description of this [shelf] (ShelfNameSheet on the
 * iPhone). [taken] are your other shelves' names. [save] gets what can be kept.
 */
@Composable
internal fun ShelfNameSheet(shelf: OpenShelf?, taken: List<String>, notes: Notes, close: () -> Unit, save: suspend (name: String, description: String?) -> Outcome) {
    val start = remember { shelf }
    // Without the one that's being saved.
    val others = remember { taken }
    val name = rememberTextFieldState(start?.name.orEmpty())
    val about = rememberTextFieldState(start?.description.orEmpty())
    /** What couldn't be kept. It's told until you change it. */
    var tried by rememberSaveable { mutableStateOf<Pair<String, String>?>(null) }
    val saving = rememberSaving("shelf ${start?.id}")
    val unsaved = name.text.toString() != start?.name.orEmpty() || about.text.toString() != start?.description.orEmpty()
    val length = about.text.trim().length
    val wrongName = (OwnShelves.name(name.text.toString(), others) as? ShelfName.Wrong)?.words?.takeIf { tried?.first == name.text.toString() }
    val wrongAbout = if (length > LONGEST && tried?.second == about.text.toString()) "That's ${Words.counted(length, "character")}. A description can have $LONGEST." else null

    fun submit() {
        val fine = OwnShelves.name(name.text.toString(), others)
        if (fine is ShelfName.Fine && length <= LONGEST) {
            tried = null
            saving.run { save(fine.name, about.text.trim().toString().ifEmpty { null }) }
        } else {
            tried = name.text.toString() to about.text.toString()
        }
    }

    AppSheet(
        if (start == null) "New shelf" else "Rename shelf",
        close = {
            saving.left(notes::show)
            close()
        },
        unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, run = ::submit),
    ) {
        FormPart(if (start == null || start.audience == ShelfAudience.Library) "Friends who can see your library see your shelves too." else start.audience.hint, wrongName ?: (saving.answer as? Outcome.Failed)?.words) {
            if (start != null) Heading("Name")
            GlassField(
                name, "Favorites, Cozy fantasy…", name = "Name", wrong = wrongName != null,
                keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = if (start == null) ImeAction.Done else ImeAction.Next), onSubmit = ::submit.takeIf { start == null } ?: {},
            )
        }
        if (start != null) {
            FormPart(wrong = wrongAbout) {
                Heading("Description")
                GlassField(about, "Optional", name = "Description", lines = 6, wrong = wrongAbout != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            }
        }
    }
}
