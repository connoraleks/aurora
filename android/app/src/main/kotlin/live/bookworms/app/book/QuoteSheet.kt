package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.NewQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickField
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.digits
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.log.Labeled
import live.bookworms.app.log.NumberField
import live.bookworms.rules.Quotes
import live.bookworms.rules.Words

/**
 * Saves a passage from the book called [title], or changes [quote] (QuoteEditorSheet on the iPhone).
 * A new one starts where you are, at [start] percent of a copy with so many [pages]. The sheet goes
 * once the database has the quote, and else keeps all you typed. [tell] hears what fails after it's gone.
 */
@Composable
fun QuoteSheet(
    quote: SavedQuote?, title: String, pages: Int?, start: Double?, chapters: suspend () -> ChapterLists,
    save: suspend (NewQuote) -> Outcome, tell: (String) -> Unit, close: () -> Unit,
) {
    val form = rememberSaveable(saver = QuoteForm.saver(quote, pages, start)) { QuoteForm(quote, pages, start) }
    val saving = rememberSaving("quote ${quote?.id}")
    LaunchedEffect(form) {
        try {
            form.knows(chapters())
        } catch (_: BackendError) {
            // The page and the percent work without them.
        }
    }
    LaunchedEffect(saving.answer) {
        (saving.answer as? Outcome.Failed)?.let { form.failed(it.words) }
    }
    AppSheet(
        if (quote == null) "Save a quote" else "Edit quote",
        close = {
            saving.left(tell)
            close()
        },
        unsaved = form.unsaved, done = saving.done(form.unsaved),
        action = SheetAction("Save", saving.busy, form.ready) { form.quote()?.let { new -> saving.run { save(new) } } },
    ) {
        fun wrong(vararg fields: QuoteField) = form.wrong?.takeIf { it.first in fields }?.second

        FormPart(wrong = wrong(QuoteField.Save, QuoteField.Body)) {
            Heading(title)
            GlassField(form.body, "Type or paste the passage", name = "The passage", lines = 14, least = 4, wrong = form.over, style = Theme.display(17).copy(fontWeight = FontWeight.Normal), keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (quote == null && form.body.text.isEmpty()) "Reading on paper? Many keyboards, like Gboard, can scan the passage with the camera." else "", Modifier.weight(1f), color = Theme.colors.inkMuted, style = Theme.footnote)
                Text("${Words.formatCount(form.length)} / ${Words.formatCount(Quotes.MAX)}", color = if (form.over) Theme.colors.danger else Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
        FormPart("Friends who haven't read that far won't be shown it.", wrong(QuoteField.Place)) {
            Heading("Where in the book")
            if (form.chapters.isNotEmpty()) PickField("Chapter", listOf("No chapter") + form.chapters.map { it.title }, (form.chapterIndex ?: -1) + 1) { form.pickChapter((it - 1).takeIf { index -> index >= 0 }) }
            val misplaced = wrong(QuoteField.Place) != null
            if ((form.pages ?: 0) > 0) Labeled("Page", null) { NumberField(form.page, "Page", "Page", misplaced, it, typed = Pages, onChange = form::pageChanged) }
            Labeled("Percent", "%") { NumberField(form.percent, "0", "Percent of the way through", misplaced, it, KeyboardType.Decimal, typed = Percents, onChange = form::percentChanged) }
        }
        FormPart(wrong = wrong(QuoteField.Note)) {
            GlassField(form.note, "Add a note (optional)", lines = 5, wrong = wrong(QuoteField.Note) != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
        }
        SwitchRow("Only me", if (form.onlyMe) "Nobody else sees this quote." else "People who can see your library see it.", form.onlyMe, { form.onlyMe = it })
    }
}

private val Pages = digits(6)
private val Percents = InputTransformation.maxLengthTrim(6)
