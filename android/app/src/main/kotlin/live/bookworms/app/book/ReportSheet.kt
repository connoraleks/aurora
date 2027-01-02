package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.RadioRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ReportReason

/** What came of sending a report. */
internal suspend fun reported(send: suspend () -> Unit): Outcome = try {
    send()
    Outcome.Saved
} catch (_: BackendError) {
    Outcome.Failed("Couldn't send the report. Try again.")
}

/** Tells the people who run Book Worms what's wrong with something (ReportSheet on the iPhone). Its [note] says who else sees it, and what of it. */
@Composable
fun ReportSheet(title: String, send: suspend (ReportReason, String) -> Outcome, note: String? = null, close: () -> Unit) {
    var reason by rememberSaveable { mutableStateOf<ReportReason?>(null) }
    val details = rememberTextFieldState()
    var sent by rememberSaveable { mutableStateOf(false) }
    val saving = rememberSaving("report")
    LaunchedEffect(saving.answer) { if (saving.answer == Outcome.Saved) sent = true }
    AppSheet(
        title,
        close = {
            saving.left {}
            close()
        },
        unsaved = !sent && details.text.isNotBlank(),
    ) {
        if (sent) {
            Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Reported. Thanks.", style = Theme.display(24))
                Text("We'll take a look. You can also block someone from their profile.", color = Theme.colors.inkMuted)
            }
        } else {
            Text("What's wrong?", Modifier.semantics { heading() }, style = Theme.display(24))
            GlassPanel(padding = 0.dp) {
                Column(Modifier.selectableGroup()) {
                    for (each in ReportReason.entries) {
                        if (each != ReportReason.entries.first()) RowDivider()
                        RadioRow(each.label, each == reason) { reason = each }
                    }
                }
            }
            FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
                GlassField(details, "Anything else we should know? (optional)", lines = 6, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
                PillButton("Send report", { reason?.let { why -> saving.run { send(why, details.text.toString()) } } }, Modifier.fillMaxWidth(), enabled = reason != null, working = saving.busy)
                if (note != null) Text(note, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
    }
}
