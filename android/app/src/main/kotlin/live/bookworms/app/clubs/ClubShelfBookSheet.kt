package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.ClubBook
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Part
import live.bookworms.app.design.Question
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ReadWhen

private const val TAKE_OFF = "Take off the shelf"

/**
 * One [book] on the club's shelf, for who looks after it: when the club read it, whether it's the
 * favorite, and a way to take it off (ClubBookDetailsSheet on the iPhone). It's [book] as it was
 * when this opened, so what's picked here stays when somebody else changes the shelf meanwhile.
 */
@Composable
internal fun ClubShelfBookSheet(book: ClubBook, reads: ClubReads, today: String, close: () -> Unit) {
    var read by rememberSaveable(stateSaver = keptAsText<ReadWhen>()) { mutableStateOf(book.read) }
    var favorite by rememberSaveable { mutableStateOf(book.favorite) }
    var asking by rememberSaveable { mutableStateOf(false) }
    val saving = rememberSaving("the club's ${book.id} on its shelf")
    val title = book.book.title
    val known by reads.page.page.collectAsStateWithLifecycle()
    // Somebody else changed the club meanwhile, so nothing picked here can be saved anymore. What this saves itself comes with its own answer.
    val closed = known.club?.takeIf { !saving.busy && saving.answer != Outcome.Saved }?.let { reads.closed(it, book) }
    val open = !saving.busy && closed == null
    val unsaved = (read != book.read || favorite != book.favorite) && closed == null
    val save = { saving.run { reads.setShelfBook(book, read, favorite) } }
    AppSheet(
        "On the club's shelf",
        close = {
            saving.left(reads.notes::show)
            close()
        },
        unsaved = unsaved && !saving.busy, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, unsaved, save), save = save,
    ) {
        FormPart(wrong = closed ?: (saving.answer as? Outcome.Failed)?.words) { Text(title, style = Theme.display(20)) }
        Part("When the club read it") {
            ReadWhenPick(title, read, today, enabled = open) {
                saving.told()
                read = it
            }
        }
        SwitchRow("Club favorite", "The favorite always has a place on the club's shelf, with a star.", favorite, {
            saving.told()
            favorite = it
        }, enabled = open)
        TextButton(TAKE_OFF, { asking = true }, enabled = open, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
    if (asking) Question("Take $title off the club's shelf?", TAKE_OFF, { saving.run { reads.takeOff(book) } }, "Its discussion goes with it, for everyone.") { asking = false }
}

/** Under a [book] the club has read: that it's the favorite, and when that was. Nothing when neither is known. */
@Composable
internal fun ClubBookWhen(book: ClubBook) {
    val words = listOfNotNull("Club favorite".takeIf { book.favorite }, book.read.text())
    if (words.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        if (book.favorite) Box(Modifier.padding(top = 2.dp)) { TextIcon(R.drawable.star_filled, 14.dp, Theme.colors.accent) }
        Text(words.joinToString(" · "), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
