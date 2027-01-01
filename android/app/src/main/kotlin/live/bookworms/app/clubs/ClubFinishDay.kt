package live.bookworms.app.clubs

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.font.FontWeight
import live.bookworms.app.book.Day
import live.bookworms.app.book.PickDay
import live.bookworms.app.data.ClubBook
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.FinishPlans

/** The day a club wants to be done with a [book] by, for who runs it (ClubFinishBySheet on the iPhone). Everyone reads a copy of their own, so it says nothing about pages a day. */
@Composable
internal fun ClubFinishDaySheet(book: ClubBook, reads: ClubReads, now: String, close: () -> Unit) {
    // As it was when the sheet opened, also once it's saved.
    val today = rememberSaveable { now }
    val had = rememberSaveable { book.finishBy != null }
    var day by rememberSaveable { mutableStateOf(ClubBooks.firstDay(book.finishBy, today)) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("finish the club's ${book.id} by")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    val save = { to: String? ->
        wrong = null
        saving.run { reads.setDay(book, to) }
    }
    AppSheet(
        "Club finish date",
        close = {
            saving.left(reads.notes::show)
            close()
        },
        done = saving.done(unsaved = false),
        action = SheetAction("Save", saving.busy) { save(day) },
    ) {
        Text(book.book.title, style = Theme.display(17))
        FormPart("The whole club sees this day. Members with the book also see it in their goals.", wrong) { Day("Finish by", day) { picking = true } }
        if (had) TextButton("Remove the date", { save(null) }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
    if (picking) PickDay(day, FinishPlans.latest(today), { picking = false }, first = today) { day = it }
}
