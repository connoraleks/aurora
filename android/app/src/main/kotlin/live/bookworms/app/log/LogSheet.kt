package live.bookworms.app.log

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.R
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TimeKeyboard
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Format
import live.bookworms.rules.LogMode
import live.bookworms.rules.ReadingTimer

/** The reading timer's time for a log: null [minutes] when nothing worth counting was timed. */
data class Timed(val minutes: Int?)

/**
 * Logs where you are in a book, however you read it (LogProgressSheet on the iPhone). [chapters]
 * asks for the book's, which come while you type. [timed] when the timer is on this book: [saved]
 * then ends it. The sheet goes once the database has the log, and else keeps all you typed.
 */
@Composable
fun LogSheet(row: ShelfRow, chapters: suspend () -> ChapterLists, actions: BookActions, close: () -> Unit, timed: Timed? = null, saved: () -> Unit = {}) {
    val form = rememberSaveable(saver = LogForm.saver(row, timed?.minutes, timed != null)) { LogForm(row, timed?.minutes, timed != null) }
    val saving = viewModel(key = "log ${row.id}") { Saving() }
    LaunchedEffect(form) {
        try {
            form.knows(chapters())
        } catch (_: BackendError) {
            // Every other way of logging works without them.
        }
    }
    LaunchedEffect(saving.answer) {
        when (val answer = saving.answer) {
            is Outcome.Failed -> form.failed(answer.words)
            Outcome.Saved -> saved()
            else -> {}
        }
    }
    AppSheet(
        "Log progress",
        close = {
            saving.left { actions.notes.show(it) }
            close()
        },
        unsaved = form.unsaved, done = saving.answer == Outcome.Saved,
        action = SheetAction("Save", saving.busy) { form.log()?.let { log -> saving.run { actions.log(row, log) } } },
    ) {
        fun wrong(vararg fields: LogField) = form.wrong?.takeIf { it.field in fields }?.words

        FormPart(wrong = wrong(LogField.Save, LogField.Format)) {
            Segments("Format", Format.entries, form.format, Format::label) { form.pick(it) }
            Segments("Log by", form.modes, form.mode, LogMode::label) { form.pick(it) }
        }
        when (form.mode) {
            LogMode.Percent -> PercentPart(form, wrong(LogField.Percent))
            LogMode.Page -> PagePart(form, wrong(LogField.Page, LogField.Pages))
            LogMode.TimeLeft, LogMode.Listened -> TimePart(form, wrong(LogField.Time, LogField.Length))
            LogMode.Chapter -> ChapterPart(form, wrong(LogField.Chapter, LogField.ChapterTime))
        }
        form.summary?.let { FormPart("Your clubs see discussion up to this point.") { Text(it, color = Theme.colors.ink) } }
        FormPart(form.minutesNote, wrong(LogField.Minutes)) {
            Labeled(ReadingTimer.Words.TIME_READ, "min") { modifier ->
                NumberField(form.minutes, if (form.timing) "0" else "Optional", "Time read, in minutes", form.wrong?.field == LogField.Minutes, modifier)
            }
        }
        FormPart("Friends and clubmates can see it.") {
            GlassField(form.note, "Add a note (optional)", lines = 6, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
        }
        if (row.status != "finished") {
            FormPart("Marks it read today. No page or time needed.") {
                PillButton(
                    "I finished the book", { form.finish()?.let { last -> saving.run { actions.finishToday(row, last.note, last.minutes, last.format) } } },
                    Modifier.fillMaxWidth(), PillKind.Secondary, enabled = !saving.busy, icon = { TextIcon(R.drawable.check, 20.dp, Theme.colors.ink) },
                )
            }
        }
    }
}

/** A number you may type, and the [name] TalkBack gives it. */
@Composable
private fun NumberField(text: TextFieldState, hint: String, name: String, wrong: Boolean, modifier: Modifier = Modifier, type: KeyboardType = KeyboardType.Number, next: Boolean = false) =
    GlassField(text, hint, modifier, name = name, wrong = wrong, keyboard = KeyboardOptions(keyboardType = type, imeAction = if (next) ImeAction.Next else ImeAction.Done))

/** Words, the field they're about, and what it counts. With large text the words go over it. */
@Composable
private fun Labeled(words: String, unit: String?, field: @Composable (Modifier) -> Unit) {
    val rest = @Composable { modifier: Modifier ->
        Row(modifier, horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            field(Modifier.weight(1f))
            if (unit != null) Text(unit, color = Theme.colors.inkMuted)
        }
    }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(words)
            rest(Modifier)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(words, Modifier.weight(1f))
            rest(Modifier.widthIn(max = 190.dp))
        }
    }
}

/** Two fields with a word between them: "112 of 272". */
@Composable
private fun Pair(between: String, first: @Composable (Modifier) -> Unit, second: @Composable (Modifier) -> Unit) =
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        first(Modifier.weight(1f))
        Text(between, color = Theme.colors.inkMuted)
        second(Modifier.weight(1f))
    }

@Composable
private fun PercentPart(form: LogForm, wrong: String?) = FormPart("Type the percent your e-reader shows, or drag.", wrong) {
    val field = @Composable { modifier: Modifier ->
        Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            NumberField(form.percent, "0", "Percent read", wrong != null, Modifier.weight(1f), KeyboardType.Decimal)
            Text("%", style = Theme.display(24))
        }
    }
    val slider = @Composable { modifier: Modifier ->
        val at = remember { SliderState(form.slider, trackRange = 0f..100f) }.also { it.value = form.slider }
        Slider(
            at, form::slide, modifier.semantics { contentDescription = "Percent read" },
            colors = SliderDefaults.colors(thumbColor = Theme.colors.accent, activeTrackColor = Theme.colors.accent, inactiveTrackColor = Theme.colors.surfaceSunken),
        )
    }
    if (Theme.largeText) {
        field(Modifier)
        slider(Modifier.fillMaxWidth())
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            field(Modifier.widthIn(max = 120.dp))
            slider(Modifier.weight(1f))
        }
    }
}

@Composable
private fun PagePart(form: LogForm, wrong: String?) {
    val from = form.fromPage
    FormPart(if (from != null) "You were on page $from. Type the page you're on now, or add to it." else "The page you're on, and how many pages your copy has.", wrong) {
        Pair(
            "of",
            { NumberField(form.page, from?.toString() ?: "Page", "Page you're on", form.wrong?.field == LogField.Page, it, next = form.pages.text.isEmpty()) },
            { NumberField(form.pages, "Pages", "Pages in your copy", form.wrong?.field == LogField.Pages, it) },
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { for (step in listOf(10, 25, 50)) SmallPill("+$step", { form.add(step) }, says = "Add $step pages") }
    }
}

@Composable
private fun TimePart(form: LogForm, wrong: String?) = FormPart(
    "h:mm. Use the whole book's time at 1× speed. In Audible, tap ⋯, Player settings, and show the time left for the whole title.", wrong,
) {
    val left = form.mode == LogMode.TimeLeft
    TimeKeyboard {
        Pair(
            if (left) "left of" else "of",
            { NumberField(form.time, if (left) "6:12" else "4:30", if (left) "Time left" else "Time listened", form.wrong?.field == LogField.Time, it, KeyboardType.Text, next = form.length.text.isEmpty()) },
            { NumberField(form.length, "10:05", "Audiobook's length", form.wrong?.field == LogField.Length, it, KeyboardType.Text) },
        )
    }
}

@Composable
private fun ChapterPart(form: LogForm, wrong: String?) {
    val chapters = form.chapters
    if (chapters.isEmpty()) {
        FormPart(wrong = wrong) { Text("No chapter list yet", color = Theme.colors.inkMuted) }
        return
    }
    val listening = form.format == Format.Audiobook
    FormPart(if (listening) "The chapter time from your player, m:ss. Leave it empty for the start of the chapter." else "Logs the start of the chapter.", wrong) {
        PickField("Chapter", chapters.map { it.title }, form.chapterIndex, none = "Pick a chapter", pick = form::pickChapter)
        if (!listening) return@FormPart
        TimeKeyboard {
            val time = @Composable { modifier: Modifier -> NumberField(form.chapterTime, "14:03", "Time in the chapter", form.wrong?.field == LogField.ChapterTime, modifier, KeyboardType.Text) }
            val side = @Composable { modifier: Modifier -> Segments("Time", listOf(false, true), form.chapterTimeIsLeft, { if (it) "left" else "in" }, modifier) { form.chapterTimeIsLeft = it } }
            if (Theme.largeText) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    time(Modifier)
                    side(Modifier)
                }
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    time(Modifier.weight(1f))
                    side(Modifier.weight(1f))
                }
            }
            if (form.chapterIndex?.let(chapters::getOrNull)?.let { it.audioStart == null } == true) {
                Labeled("Chapter length", null) { NumberField(form.chapterLength, "42:10", "Chapter length", false, it, KeyboardType.Text) }
            }
        }
    }
}
