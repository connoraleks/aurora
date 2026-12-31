package live.bookworms.app.friends

import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.rules.ProfileShowcase
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer

private val Most = InputTransformation.maxLengthTrim(ProfileShowcase.LONGEST_ANSWER)

/** Up to three questions of twelve, each answered in a line. */
@Composable
internal fun QuestionsStep(parts: PageParts, close: () -> Unit) = StepSheet(PageStep.Questions, parts.your, parts.notes, close) { page ->
    val answers = page.now.answers
    val full = answers.size >= ProfileShowcase.MOST_ANSWERS
    for (answer in answers) key(answer.prompt) { Answer(answer, page) }
    FormPart(if (full) "That's all three. Remove one to swap it out." else "Pick up to 3 and answer each in a line. Anyone who can see your profile sees your answers.", page.wrong) {
        if (!full) {
            var open by remember { mutableStateOf(false) }
            Box {
                SmallPill(if (answers.isEmpty()) "Pick a question" else "Add another question", { open = true }, after = R.drawable.down, enabled = page.still)
                ChoiceMenu(open, { open = false }, Prompt.entries.filter { prompt -> answers.none { it.prompt == prompt } }.map { prompt ->
                    Choice(prompt.label) { page.change { it.copy(answers = it.answers + PromptAnswer(prompt, "")) } }
                })
            }
        }
    }
}

@Composable
private fun Answer(answer: PromptAnswer, page: Changing) = Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
    val prompt = answer.prompt
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) { Heading(prompt.label) }
        TakeOff("Remove: ${prompt.label}", page.still) { page.change { now -> now.copy(answers = now.answers.filter { it.prompt != prompt }) } }
    }
    val text = rememberTextFieldState(answer.answer)
    GlassField(
        text, "Your answer", name = prompt.label, enabled = page.still, lines = 3, least = 1, typed = Most, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences),
        onChange = {
            val now = "${text.text}"
            if (page.now.answers.any { it.prompt == prompt && it.answer != now }) page.change { all -> all.copy(answers = all.answers.map { if (it.prompt == prompt) PromptAnswer(prompt, now) else it }) }
        },
    )
}

/** Takes something off your page. It [says] what. */
@Composable
internal fun TakeOff(says: String, enabled: Boolean, off: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).clickable(enabled, role = Role.Button, onClick = off).semantics { contentDescription = says }, contentAlignment = Alignment.Center,
) { Icon(painterResource(R.drawable.minus), null, Modifier.size(24.dp).border(1.5.dp, Theme.colors.inkMuted, CircleShape).padding(4.dp), tint = Theme.colors.inkMuted) }
