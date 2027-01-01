package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.font.FontWeight
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.NumberStepper
import live.bookworms.app.design.Question
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.ClubGoal.Kind

/** Sets a club's goal for a year, or takes it away (ClubGoalEditor on the iPhone). */
@Composable
internal fun ClubGoalSheet(model: ClubGoalModel, about: SettingGoal, members: Int, close: () -> Unit) {
    val year = about.year
    /** Each kind keeps its own number, from the one it opened with or what suits the club. */
    val first = rememberSaveable(saver = keptAsText()) { Kind.entries.associateWith<Kind, Int?> { kind -> about.goal?.takeIf { it.kind == kind }?.target ?: ClubGoal.suggested(kind, members) } }
    val was = about.goal?.kind ?: Kind.Books
    var kind by rememberSaveable { mutableStateOf(was) }
    var numbers by rememberSaveable(stateSaver = keptAsText<Map<Kind, Int?>>()) { mutableStateOf(first) }
    var removing by rememberSaveable { mutableStateOf(false) }
    val saving = rememberSaving("goal of ${model.clubId} for $year")
    val number = numbers.getValue(kind)
    val unsaved = kind != was || numbers != first
    val save = { saving.run { model.set(year, kind, number) } }
    val fits = number != null && number in kind.range
    AppSheet(
        "$year club goal",
        close = {
            saving.left { model.notes.show(it) }
            close()
        },
        unsaved = unsaved,
        done = saving.done(unsaved = unsaved),
        action = SheetAction("Save", saving.busy, enabled = fits, save),
        save = save.takeIf { fits },
    ) {
        Segments("Count", Kind.entries, kind, { if (it == Kind.Books) "Books finished" else "Pages read" }) { kind = it }
        FormPart(ClubGoal.hint(kind, members), (saving.answer as? Outcome.Failed)?.words) {
            key(kind) { NumberStepper("${if (kind == Kind.Books) "Books" else "Pages"} in $year", number, kind.range, kind.step) { numbers = numbers + (kind to it) } }
        }
        if (about.goal != null) TextButton("Remove the goal", { removing = true }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
    if (removing) Question("Remove the $year goal?", "Remove", { saving.run { model.set(year, was, null) } }, "What everyone has read so far still counts if you set one again.") { removing = false }
}
