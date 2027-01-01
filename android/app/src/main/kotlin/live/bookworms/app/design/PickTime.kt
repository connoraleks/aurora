package live.bookworms.app.design

import android.text.format.DateFormat
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LocalTonalElevationEnabled
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.TimeInput
import androidx.compose.material3.TimeInputDefaults
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDefaults
import androidx.compose.material3.TimePickerDialog
import androidx.compose.material3.TimePickerDialogDefaults
import androidx.compose.material3.TimePickerDisplayMode
import androidx.compose.material3.TimePickerLayoutType
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** Android's own clock, for a [minute] of the day. Its numbers can be typed too, and only that where a clock has no room. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PickTime(minute: Int, close: () -> Unit, pick: (Int) -> Unit) = OnCard {
    val state = rememberTimePickerState(minute / 60, minute % 60, DateFormat.is24HourFormat(LocalContext.current))
    var typing by rememberSaveable { mutableStateOf(false) }
    val height = LocalConfiguration.current.screenHeightDp.dp
    val roomy = height >= TimePickerDialogDefaults.MinHeightForTimePicker && !Theme.largeText
    val mode = if (roomy && !typing) TimePickerDisplayMode.Picker else TimePickerDisplayMode.Input
    val colors = TimePickerDefaults.colors(
        clockDialColor = Theme.colors.surfaceSunken, clockDialSelectedContentColor = Theme.colors.primaryInk, clockDialContentColor = Theme.colors.ink, selectorColor = Theme.colors.primary,
        containerColor = Theme.card.surfaceRaised, periodSelectorBorderColor = Theme.colors.fieldEdge,
        periodSelectorSelectedContainerColor = Theme.colors.primary, periodSelectorSelectedContentColor = Theme.colors.primaryInk,
        periodSelectorContainerColor = Theme.card.surfaceRaised, periodSelectorContentColor = Theme.colors.inkMuted,
        timeSelectorSelectedContainerColor = Theme.colors.primary, timeSelectorSelectedContentColor = Theme.colors.primaryInk,
        timeSelectorContainerColor = Theme.colors.surfaceSunken, timeSelectorContentColor = Theme.colors.ink,
    )
    val typed = TimeInputDefaults.colors(
        periodSelectorBorderColor = Theme.colors.fieldEdge, periodSelectorSelectedContainerColor = Theme.colors.primary, periodSelectorSelectedContentColor = Theme.colors.primaryInk,
        periodSelectorContainerColor = Theme.card.surfaceRaised, periodSelectorContentColor = Theme.colors.inkMuted,
        timeTextFieldColors = OutlinedTextFieldDefaults.colors(
            focusedContainerColor = Theme.colors.surfaceSunken, unfocusedContainerColor = Theme.colors.surfaceSunken, focusedTextColor = Theme.colors.ink, unfocusedTextColor = Theme.colors.ink,
            focusedBorderColor = Theme.colors.focus, unfocusedBorderColor = Theme.colors.fieldEdge, cursorColor = Theme.colors.accent,
            errorContainerColor = Theme.colors.surfaceSunken, errorTextColor = Theme.colors.ink, errorBorderColor = Theme.colors.danger, errorCursorColor = Theme.colors.danger,
        ),
    )
    // The clock stands under its numbers as long as there's the height for it.
    val layout = if (height >= 600.dp) TimePickerLayoutType.Vertical else TimePickerLayoutType.Horizontal
    val strong = Theme.callout.copy(fontWeight = FontWeight.SemiBold)
    CompositionLocalProvider(LocalTonalElevationEnabled provides false) {
        TimePickerDialog(
            close,
            confirmButton = {
                TextButton("Set", {
                    pick(state.hour * 60 + state.minute)
                    close()
                }, Modifier.padding(start = 12.dp), color = Theme.colors.accent, style = strong)
            },
            title = { TimePickerDialogDefaults.Title(mode) },
            modeToggleButton = if (roomy) ({ TimePickerDialogDefaults.DisplayModeToggle({ typing = !typing }, mode) }) else null,
            dismissButton = { TextButton("Cancel", close, style = strong) },
            containerColor = Theme.card.surfaceRaised,
        ) { if (mode == TimePickerDisplayMode.Picker) TimePicker(state, colors = colors, layoutType = layout) else TimeInput(state, colors = typed) }
    }
}
