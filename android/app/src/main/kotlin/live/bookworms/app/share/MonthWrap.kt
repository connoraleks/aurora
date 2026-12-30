package live.bookworms.app.share

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.PicturesBackend
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.PickField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.rules.Moment
import live.bookworms.rules.MonthWraps
import live.bookworms.rules.WrapMonth

/** The months you can make a picture of. [months] is null until they came, and [failed] when they didn't. */
data class Wraps(val months: List<WrapMonth>? = null, val failed: Boolean = false)

/** Asked each time the sheet opens, since you may have read on. Those from before stay meanwhile. */
class MonthWrapModel(private val backend: PicturesBackend, val today: () -> String = { LocalDate.now(ZoneId.systemDefault()).toString() }) : ViewModel() {
    private val known = MutableStateFlow(Wraps())
    val wraps: StateFlow<Wraps> = known.asStateFlow()
    private var work: Job? = null

    fun load() {
        if (work?.isActive == true) return
        known.value = known.value.copy(failed = false)
        work = viewModelScope.launch {
            known.value = try {
                Wraps(MonthWraps.known(backend.monthWraps(ZoneId.systemDefault())).filter { it.stats.isNotEmpty() })
            } catch (_: BackendError) {
                known.value.copy(failed = true)
            }
        }
    }
}

/** What you chose: the [month], the numbers for each one you changed, and whether its covers are on it. */
@Serializable
private data class Choices(val month: String? = null, val picks: Map<String, List<String>> = emptyMap(), val covers: Boolean = true) {
    fun picked(month: WrapMonth): List<String> = picks[month.month]?.filter { it in month.available }?.ifEmpty { null } ?: MonthWraps.picks(month.available)
}

/** A month of reading as a picture (MonthWrapSheet on the iPhone): which month, up to four of its numbers, and its covers or not. The picture opens over it. */
@Composable
fun MonthWrapSheet(model: MonthWrapModel, studio: PictureStudio, files: PictureFiles, close: () -> Unit) {
    val wraps by model.wraps.collectAsStateWithLifecycle()
    var choices by rememberSaveable(stateSaver = keptAsText<Choices>()) { mutableStateOf(Choices()) }
    var picture by rememberSaveable(stateSaver = keptAsText<Moment.Month?>()) { mutableStateOf(null) }
    LaunchedEffect(model) { model.load() }
    AppSheet(MonthWraps.TITLE, close, way = "Close") {
        val months = wraps.months
        val current = months?.let { all -> (choices.month ?: MonthWraps.first(all.map { it.month }, model.today())).let { month -> all.find { it.month == month } } ?: all.firstOrNull() }
        when {
            current != null -> Pick(months, current, choices, { choices = it }) { picture = it }
            months != null -> EmptyNote("Nothing to wrap yet", "Finish a book or log some reading and the month shows up here.")
            wraps.failed -> EmptyNote("Couldn't load your months", "Check your connection and try again.") { PillButton("Try again", model::load) }
            else -> Waiting("Loading your months")
        }
    }
    picture?.let { SharePictureSheet(it, studio, files) { picture = null } }
}

@Composable
private fun Pick(months: List<WrapMonth>, current: WrapMonth, choices: Choices, change: (Choices) -> Unit, see: (Moment.Month) -> Unit) {
    val picked = choices.picked(current)
    PickField("Month", months.map { it.title }, months.indexOf(current)) { change(choices.copy(month = months[it].month)) }
    FormPart(
        when {
            picked.size >= MonthWraps.MOST -> "That's a full picture. Switch one off to swap in another."
            MonthWraps.BOOKS in current.available -> "Imported books count as finished. Pages, time and days come from what you logged."
            else -> "Pages, time and days come from what you logged."
        },
    ) {
        Text("On the picture (up to ${MonthWraps.MOST})", Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.callout)
        for (line in current.stats) SwitchRow(
            line.text, null, line.stat in picked,
            { change(choices.copy(month = current.month, picks = choices.picks + (current.month to MonthWraps.toggle(picked, line.stat)))) }, enabled = MonthWraps.canToggle(picked, line.stat),
        )
        if (current.hasCovers) SwitchRow("The month's covers", null, choices.covers, { change(choices.copy(covers = it)) })
    }
    PillButton(
        "See the picture", { see(Moment.Month(current.month, current.title, picked, choices.covers && current.hasCovers)) }, Modifier.fillMaxWidth(),
        icon = { ButtonIcon(R.drawable.picture, PillKind.Primary) },
    )
}
