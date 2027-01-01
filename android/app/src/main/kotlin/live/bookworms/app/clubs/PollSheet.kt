package live.bookworms.app.clubs

import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import java.util.UUID
import live.bookworms.app.auth.takesFocus
import live.bookworms.app.book.Heading
import live.bookworms.app.data.PollsBackend
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Meetings

/** Something to ask the club (NewPollSheet on the iPhone). Answers left blank don't count. */
@Composable
internal fun PollSheet(model: PollsModel, close: () -> Unit) {
    val form = rememberSaveable { UUID.randomUUID().toString() }
    val question = rememberTextFieldState()
    val options = List(PollsBackend.MOST_OPTIONS) { rememberTextFieldState() }
    var shown by rememberSaveable { mutableIntStateOf(3) }
    var many by rememberSaveable { mutableStateOf(false) }
    /** The one that was just added, which takes the cursor. */
    var added by remember { mutableStateOf<Int?>(null) }
    val saving = rememberSaving("new poll")

    val longQuestion = question.tooLong(PollsBackend.LONGEST_QUESTION)
    val answers = options.take(shown)
    val written = answers.filter { it.text.isNotBlank() }
    AppSheet(
        "New poll",
        close = {
            saving.left { model.notes.show(it) }
            close()
        },
        unsaved = question.text.isNotBlank() || written.isNotEmpty(),
        done = saving.done(unsaved = false),
        action = SheetAction("Create", saving.busy, question.text.isNotBlank() && written.size >= PollsBackend.LEAST_OPTIONS && longQuestion == null && written.all { it.tooLong(PollsBackend.LONGEST_OPTION) == null }) {
            saving.run { model.create(form, "${question.text}", answers.map { "${it.text}" }, many) }
        },
    ) {
        FormPart(wrong = longQuestion) {
            GlassField(question, "Question", lines = 6, least = 1, wrong = longQuestion != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
        }
        FormPart { Heading("Options") }
        for ((at, option) in answers.withIndex()) {
            val long = option.tooLong(PollsBackend.LONGEST_OPTION)
            FormPart(wrong = long) {
                GlassField(
                    option, "Option ${at + 1}", if (at == added) Modifier.takesFocus() else Modifier, wrong = long != null,
                    keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = if (at == shown - 1) ImeAction.Done else ImeAction.Next),
                )
            }
        }
        if (shown < options.size) CardAction("Add option") {
            added = shown
            shown++
        }
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) { SwitchRow("Allow picking more than one", null, many, { many = it }) }
    }
}

/** What to say about more than it takes. */
internal fun TextFieldState.tooLong(most: Int) = Meetings.tooLong("${text.trim()}", most)
