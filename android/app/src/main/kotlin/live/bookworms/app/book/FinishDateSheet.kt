package live.bookworms.app.book

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days

/**
 * When you finished a book you read before, or a day you don't remember, or another day for a
 * finished one (FinishDateSheet on the iPhone). It starts with the day [from], or else the book's own.
 */
@Composable
fun FinishDateSheet(row: ShelfRow, actions: BookActions, from: String? = null, close: () -> Unit) {
    val today = remember { LocalDate.now().toString() }
    // Once it's saved the book is finished, but the sheet is still what it was.
    val finished = rememberSaveable { row.status == "finished" }
    var remembers by rememberSaveable { mutableStateOf((from ?: row.finishedOn) != null) }
    var day by rememberSaveable { mutableStateOf(from ?: row.finishedOn ?: today) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("finish ${row.id}")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    AppSheet(
        if (finished) "Finish date" else "Read it before",
        close = {
            saving.left { actions.notes.show(it) }
            close()
        },
        done = saving.done(unsaved = false),
        action = SheetAction("Save", saving.busy) {
            wrong = null
            saving.run { actions.finishEarlier(row, day.takeIf { remembers }) }
        },
    ) {
        FormPart(
            if (remembers) "Counts toward that year's books. Books read before you shelved them don't add to your time read."
            else "It stays in your library as read, without counting toward any year or your time read.",
            wrong,
        ) {
            SwitchRow("I remember when", null, remembers, { remembers = it })
            if (remembers) Day("Finished on", day) { picking = true }
        }
    }
    if (picking) PickDay(day, today, { picking = false }) { day = it }
}

/** A day that's picked, and opens the phone's calendar. */
@Composable
internal fun Day(name: String, day: String, open: () -> Unit) = PickedField(name, Days.text(day, "MMM d, yyyy"), R.drawable.calendar, "Pick a day", open = open)

/** A day or a time as it's picked. TalkBack [says] what it opens. */
@Composable
internal fun PickedField(name: String, words: String, @DrawableRes icon: Int, says: String, modifier: Modifier = Modifier, shown: String = "$name $words", open: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        modifier.fillMaxWidth().clip(shape).background(Theme.colors.surfaceSunken).border(1.dp, Theme.colors.fieldEdge, shape)
            .clickable(onClickLabel = says, role = Role.Button, onClick = open).semantics(mergeDescendants = true) { contentDescription = "$name: $words" }
            .heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(shown, Modifier.weight(1f), color = Theme.colors.ink)
        TextIcon(icon, 20.dp, Theme.colors.inkMuted)
    }
}

/** Android's own calendar, from [first] to [last]. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PickDay(day: String, last: String, close: () -> Unit, first: String = "1900-01-01", pick: (String) -> Unit) = OnCard {
    val years = first.take(4).toInt()..last.take(4).toInt()
    val state = rememberDatePickerState(
        initialSelectedDateMillis = LocalDate.parse(day).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
        yearRange = years,
        selectableDates = remember(first, last) {
            object : SelectableDates {
                override fun isSelectableDate(utcTimeMillis: Long) = dayOf(utcTimeMillis) in first..last
                override fun isSelectableYear(year: Int) = year in years
            }
        },
    )
    val colors = DatePickerDefaults.colors(
        containerColor = Theme.card.surfaceRaised, titleContentColor = Theme.colors.inkMuted, headlineContentColor = Theme.colors.ink,
        weekdayContentColor = Theme.colors.inkMuted, subheadContentColor = Theme.colors.inkMuted, navigationContentColor = Theme.colors.ink,
        dayContentColor = Theme.colors.ink, disabledDayContentColor = Theme.colors.inkFaint, yearContentColor = Theme.colors.ink, disabledYearContentColor = Theme.colors.inkFaint,
        selectedDayContainerColor = Theme.colors.primary, selectedDayContentColor = Theme.colors.primaryInk,
        selectedYearContainerColor = Theme.colors.primary, selectedYearContentColor = Theme.colors.primaryInk, currentYearContentColor = Theme.colors.accent,
        todayContentColor = Theme.colors.accent, todayDateBorderColor = Theme.colors.accent, dividerColor = Theme.colors.line,
    )
    val strong = Theme.callout.copy(fontWeight = FontWeight.SemiBold)
    DatePickerDialog(
        close,
        confirmButton = {
            TextButton("Set", {
                state.selectedDateMillis?.let { pick(dayOf(it)) }
                close()
            }, Modifier.padding(start = 12.dp), color = Theme.colors.accent, style = strong)
        },
        dismissButton = { TextButton("Cancel", close, style = strong) },
        colors = colors,
    ) { DatePicker(state, colors = colors) }
}

private fun dayOf(utc: Long): String = Instant.ofEpochMilli(utc).atOffset(ZoneOffset.UTC).toLocalDate().toString()
