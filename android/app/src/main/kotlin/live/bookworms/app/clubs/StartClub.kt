package live.bookworms.app.clubs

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
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Words

/** As long as the database keeps them. */
private const val LONGEST_NAME = 80
private const val LONGEST_ABOUT = 1_000

/** Names a new club, which is yours then and [open]s (NewClubSheet on the iPhone). */
@Composable
internal fun StartClubSheet(store: ClubStore, notes: Notes, open: (clubId: String) -> Unit, close: () -> Unit) {
    val name = rememberTextFieldState()
    val about = rememberTextFieldState()
    /** What was too long. It's told until you change it. */
    var tried by rememberSaveable { mutableStateOf<Pair<String, String>?>(null) }
    val saving = rememberGettingIn("start a club")
    val called = name.text.trim().toString()
    val said = about.text.trim().toString()
    val wrongName = if (called.length > LONGEST_NAME && tried?.first == called) "That's ${Words.counted(called.length, "character")}. A club's name can have $LONGEST_NAME." else null
    val wrongAbout = if (said.length > LONGEST_ABOUT && tried?.second == said) "That's ${Words.counted(said.length, "character")}. This can have ${Words.formatCount(LONGEST_ABOUT)}." else null
    AppSheet("Start a club", { saving.left(notes, close, open) }, unsaved = called.isNotEmpty() || said.isNotEmpty(), done = saving.done(unsaved = false)) {
        FormPart(wrong = wrongName) {
            GlassField(name, "Club name", wrong = wrongName != null, keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Next))
        }
        FormPart(wrong = wrongAbout) {
            GlassField(about, "What's it about? (optional)", lines = 6, least = 3, wrong = wrongAbout != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
        }
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            PillButton("Create club", {
                if (called.length > LONGEST_NAME || said.length > LONGEST_ABOUT) tried = called to said else saving.into { store.create(called, said) }
            }, Modifier.fillMaxWidth(), enabled = called.isNotEmpty(), working = saving.busy)
        }
    }
}
