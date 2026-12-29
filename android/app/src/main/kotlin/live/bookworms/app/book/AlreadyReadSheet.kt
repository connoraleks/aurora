package live.bookworms.app.book

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import java.time.LocalDate
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.StarPicker
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.key
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Words

/**
 * A book you read before it was in your library: when, if you remember, and your stars
 * (AlreadyReadSheet on the iPhone).
 */
@Composable
fun AlreadyReadSheet(book: FoundBook, adding: Adding, notes: Notes, close: () -> Unit) {
    val today = remember { LocalDate.now().toString() }
    var remembers by rememberSaveable { mutableStateOf(false) }
    var day by rememberSaveable { mutableStateOf(today) }
    var stars by rememberSaveable { mutableStateOf<Int?>(null) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("already read ${book.key}")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    AppSheet(
        "Already read",
        close = {
            saving.left(notes::show)
            close()
        },
        done = saving.done(unsaved = false),
        action = SheetAction("Add", saving.busy) {
            wrong = null
            saving.run { adding.alreadyRead(book, day.takeIf { remembers }, stars) }
        },
    ) {
        FormPart(
            if (remembers) "Counts toward that year's books. Books you read before adding them don't add to your time read."
            else "It goes in your history as read, without counting toward any year or your time read.",
            wrong,
        ) {
            SwitchRow("I remember when I finished", null, remembers, { remembers = it })
            if (remembers) Day("Finished on", day) { picking = true }
        }
        FormPart {
            Heading("Your rating (optional)")
            Beside(Modifier.fillMaxWidth()) {
                StarPicker(stars, "Your rating") { stars = it }
                if (stars != null) TextButton("Clear", { stars = null }, color = Theme.colors.accent)
            }
            Text(stars?.let(Words::formatStars) ?: "Not rated", Modifier.clearAndSetSemantics {}, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    if (picking) PickDay(day, today, { picking = false }) { day = it }
}
