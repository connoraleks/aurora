package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.util.Locale
import kotlin.math.roundToInt
import live.bookworms.rules.ColorMath
import live.bookworms.rules.Hsv
import live.bookworms.rules.colorName

/** What a tap gives, each with a name of its own. */
internal val readyColors = listOf("#e53935", "#ef6c00", "#fdd835", "#43a047", "#2f6f73", "#5b8def", "#283593", "#8e5bd0", "#d81b60", "#7a4b26", "#808080", "#111111")

/** All the way around, for a picker's edge and the hue's track. */
private val hues = (0..6).map { color(ColorMath.toHex(ColorMath.fromHsv(Hsv(it * 60.0, 1.0, 1.0)))) }

/** What the color is for, with the color itself in a ring of all of them. It opens what picks another. */
@Composable
fun ColorRow(title: String, hex: String, enabled: Boolean = true, heading: Boolean = false, open: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(enabled, role = Role.Button, onClick = open).heightIn(min = 48.dp).semantics {
        stateDescription = colorName(hex)
        if (heading) heading()
    },
    Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
) {
    Text(title, Modifier.weight(1f), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
    Box(Modifier.size(32.dp).border(3.dp, Brush.sweepGradient(hues), CircleShape).padding(5.dp).background(color(hex), CircleShape).border(1.dp, Theme.colors.line, CircleShape))
}

/**
 * Picks any color: by its hue, saturation and brightness, one of a few, or its number. What you
 * pick is [pick]ed right away, so [sample] shows it, and the ✕ only closes.
 */
@Composable
fun ColorSheet(title: String, hex: String, pick: (String) -> Unit, close: () -> Unit, sample: @Composable () -> Unit) {
    var at by rememberSaveable(stateSaver = hsvSaver) { mutableStateOf(ColorMath.toHsv(ColorMath.rgb(hex))) }
    var now by rememberSaveable { mutableStateOf(hex) }
    val number = rememberTextFieldState(hex.digits)
    fun take(color: String, from: Hsv = ColorMath.toHsv(ColorMath.rgb(color)).orAsBefore(at), tapped: Boolean = false) {
        at = from
        // A ready-made theme may show the very color you tap. Then it's yours from now on.
        if (color == now && !tapped) return
        now = color
        if ("#${number.text}".lowercase(Locale.ROOT) != color) number.setTextAndPlaceCursorAtEnd(color.digits)
        pick(color)
    }
    AppSheet(title, close, way = "Close") {
        sample()
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            val name = colorName(now)
            val slide = { to: Hsv -> take(ColorMath.toHex(ColorMath.fromHsv(to)), to) }
            // The ends of the hues are the same red, so the last one stops just before it.
            Shade("Hue", at.h.toFloat(), 359f, name, now, hues) { slide(at.copy(h = it.toDouble())) }
            Shade("Saturation", at.s.toFloat(), 1f, "${(at.s * 100).roundToInt()}%, $name", now, listOf(at.copy(s = 0.0), at.copy(s = 1.0)).map { it.shown }) { slide(at.copy(s = it.toDouble())) }
            Shade("Brightness", at.v.toFloat(), 1f, "${(at.v * 100).roundToInt()}%, $name", now, listOf(at.copy(v = 0.0), at.copy(v = 1.0)).map { it.shown }) { slide(at.copy(v = it.toDouble())) }
        }
        Column(Modifier.selectableGroup(), Arrangement.spacedBy(4.dp)) {
            for (row in readyColors.chunked(6)) Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { for (one in row) Ready(one, one == now) { take(one, tapped = true) } }
        }
        FormPart("The color's number, if you know it: six letters or digits.") {
            GlassField(
                number, "2F6F73", name = "Color number", before = "#", typed = sixDigits,
                keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii),
                onChange = { if (number.text.length == 6) take("#${number.text}".lowercase(Locale.ROOT)) },
            )
        }
    }
}

private val hsvSaver = listSaver<Hsv, Double>({ listOf(it.h, it.s, it.v) }, { (h, s, v) -> Hsv(h, s, v) })

private val String.digits get() = drop(1).uppercase(Locale.ROOT)

private val Hsv.shown get() = color(ColorMath.toHex(ColorMath.fromHsv(this)))

/** A gray has no hue and black no saturation either, so those stay where they were. */
private fun Hsv.orAsBefore(before: Hsv) = if (v == 0.0) before.copy(v = 0.0) else if (s == 0.0) copy(h = before.h) else this

/** A whole one may be pasted with its #. What can't be a color's number isn't let in. */
private val sixDigits = InputTransformation {
    val typed = asCharSequence().trim().removePrefix("#")
    if (typed.length > 6 || !typed.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) revertAllChanges()
    else if (typed.length != length) replace(0, length, typed)
}

/** One side of a color, on a track of what it can be. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Shade(name: String, value: Float, most: Float, says: String, hex: String, track: List<Color>, change: (Float) -> Unit) = Column {
    Text(name, Modifier.clearAndSetSemantics {}, color = Theme.colors.inkMuted, style = Theme.footnote)
    val state = remember { SliderState(value, trackRange = 0f..most) }.also { it.value = value }
    Slider(
        state, change, Modifier.fillMaxWidth().semantics {
            contentDescription = name
            stateDescription = says
        },
        thumb = { Box(Modifier.size(28.dp).background(Color.White, CircleShape).border(1.dp, Color.Black.copy(alpha = 0.5f), CircleShape).padding(4.dp).background(color(hex), CircleShape)) },
        track = { Box(Modifier.fillMaxWidth().height(16.dp).background(Brush.horizontalGradient(track), CircleShape).border(1.dp, Theme.colors.fieldEdge, CircleShape)) },
    )
}

@Composable
private fun Ready(hex: String, picked: Boolean, pick: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).selectable(picked, role = Role.RadioButton, onClick = pick).semantics { contentDescription = colorName(hex) },
    Alignment.Center,
) {
    Box(Modifier.size(40.dp).border(if (picked) 2.dp else 1.dp, if (picked) Theme.colors.ink else Theme.colors.fieldEdge, CircleShape).padding(if (picked) 5.dp else 1.dp).background(color(hex), CircleShape))
}
