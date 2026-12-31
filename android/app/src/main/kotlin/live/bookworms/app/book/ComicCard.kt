package live.bookworms.app.book

import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import kotlin.math.ceil
import kotlinx.coroutines.launch
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TitledCard
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.key
import live.bookworms.rules.ComicSeries

/** Catching up on a run from one of its issues: every earlier one read at once (ComicPanel on the iPhone). */
@Composable
internal fun ComicCard(run: ComicSeries, position: Double?, adding: Adding) = TitledCard("Catch up on the run") {
    val today = remember { LocalDate.now().toString() }
    val through = rememberTextFieldState(position?.takeIf { it > 1 }?.let { "${ceil(it).toInt() - 1}" }.orEmpty())
    var dated by rememberSaveable { mutableStateOf(false) }
    var day by rememberSaveable { mutableStateOf(today) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val busy = run.key in adding.busy.collectAsStateWithLifecycle().value
    val scope = rememberCoroutineScope()
    // A keyboard may only have a comma.
    val last = through.text.toString().replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 }
    FormPart("Comic details from Metron.", wrong) {
        Heading("Mark earlier issues read")
        GlassField(
            through, "12", name = "Read through issue", before = "Issues #1 to #", wrong = wrong != null,
            keyboard = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done), onChange = { wrong = null },
        )
        SwitchRow("On a date", null, dated, { dated = it })
        if (dated) Day("Read on", day) { picking = true }
        PillButton("Mark read", {
            wrong = null
            scope.launch { (adding.addSeries(run, "finished", last, day.takeIf { dated }) as? Outcome.Failed)?.let { wrong = it.words } }
        }, kind = PillKind.Secondary, enabled = last != null && !busy, working = busy)
    }
    if (picking) PickDay(day, today, { picking = false }) { day = it }
}
