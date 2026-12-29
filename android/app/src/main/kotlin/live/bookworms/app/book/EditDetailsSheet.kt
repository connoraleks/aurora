package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickField
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Comics
import live.bookworms.rules.Format
import live.bookworms.rules.Genres
import live.bookworms.rules.Series
import live.bookworms.rules.SeriesEdit
import live.bookworms.rules.SeriesPlacement
import live.bookworms.rules.TitleSeries
import live.bookworms.rules.Words

/**
 * What you can change about your copy, with one Save that writes only what you changed
 * (BookDetailsSheet on the iPhone). [named] is the series it's named after, which only your whole
 * library tells. The kind of comic is everybody's, so not everybody [canSetKind].
 */
@Composable
fun EditDetailsSheet(row: ShelfRow, named: TitleSeries?, canSetKind: Boolean, actions: BookActions, close: () -> Unit) {
    val start = remember { row }
    val source = remember { start.seriesSource(named) }
    val series = remember { Series.of(source) }
    val own = remember { Series.ofBook(source) }
    val name = rememberTextFieldState(series?.name.orEmpty())
    val number = rememberTextFieldState(series.number)
    val savedGenre = remember { Genres.all.find { it.slug == start.ownGenre }?.slug }
    val savedFormat = remember { Format.entries.find { it.key == start.format } }
    var genre by rememberSaveable { mutableStateOf(savedGenre) }
    var format by rememberSaveable { mutableStateOf(savedFormat) }
    var kind by rememberSaveable { mutableStateOf(start.book.comicKind) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = viewModel(key = "details ${row.id}") { Saving() }

    fun shows(placement: SeriesPlacement?) = name.text.toString() == placement?.name.orEmpty() && number.text.toString() == placement.number
    fun fill(placement: SeriesPlacement?) {
        name.setTextAndPlaceCursorAtEnd(placement?.name.orEmpty())
        number.setTextAndPlaceCursorAtEnd(placement.number)
        wrong = null
    }
    fun save() {
        val edit = Series.edit(source, name.text.toString(), number.text.toString())
        wrong = (edit as? SeriesEdit.Problem)?.words
        if (wrong != null) return
        val changes = listOfNotNull(
            (edit as? SeriesEdit.Save)?.let { CopyChange.Series(it.name, it.position) },
            if (genre != savedGenre) CopyChange.Genre(genre) else null,
            if (format != savedFormat) CopyChange.Format(format?.key) else null,
        )
        val newKind = kind.takeIf { canSetKind && it != start.book.comicKind }
        saving.run { if (changes.isEmpty() && newKind == null) Outcome.Saved else actions.saveDetails(row, changes, newKind) }
    }

    AppSheet(
        "Edit details",
        close = {
            saving.left { actions.notes.show(it) }
            close()
        },
        unsaved = !shows(series), done = saving.answer == Outcome.Saved,
        action = SheetAction("Save", saving.busy, ::save),
    ) {
        FormPart(if (series != null && !series.confirmed && shows(series)) "Guessed from the title." else null, wrong ?: (saving.answer as? Outcome.Failed)?.words) {
            Heading("Series")
            GlassField(name, "Not in a series", name = "Series", keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Next), onChange = { wrong = null })
            GlassField(number, "Number, like 3", name = "Number in the series", wrong = wrong != null, keyboard = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done), onChange = { wrong = null })
            // These only fill in the fields. Save keeps them.
            val none = name.text.isEmpty() && number.text.isEmpty()
            val back = own != null && !shows(own)
            if (!none || back) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (!none) SmallPill("Not in a series", { fill(null) })
                    if (back) SmallPill("Use the book's series", { fill(own) })
                }
            }
        }
        FormPart("Which shelf it sits on when you group your Library by genre.") {
            Heading("Genre")
            val all = Genres.all
            PickField("Genre", listOf("The book's own genre") + all.map { it.label }, all.indexOfFirst { it.slug == genre } + 1) { genre = all.getOrNull(it - 1)?.slug }
        }
        FormPart("How you read it. Your reader portrait counts it.") {
            Heading("Format")
            PickField("Format", listOf("Not set") + Format.entries.map { it.label }, Format.entries.indexOf(format) + 1) { format = Format.entries.getOrNull(it - 1) }
        }
        if (canSetKind) {
            FormPart("Changes the book for everyone who has it.") {
                Heading("Kind of comic")
                // Once somebody said it's a comic, it stays one.
                val kinds = if (start.book.comicKind == null) listOf(null) + Comics.KINDS else Comics.KINDS
                PickField("Kind of comic", kinds.map { Comics.kindLabel(it) ?: "Not a comic" }, kinds.indexOf(kind)) { kind = kinds[it] }
            }
        }
    }
}

private val SeriesPlacement?.number: String get() = this?.position?.let(Series::number).orEmpty()
