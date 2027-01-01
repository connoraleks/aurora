package live.bookworms.app.design

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import kotlin.math.roundToInt
import live.bookworms.rules.Discussion

/** A percent of the book, whole ones from the [earliest] on. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlaceSlider(name: String, place: Double, earliest: Double, move: (Double) -> Unit) = Column {
    val says = Discussion.place(place)
    // Nothing comes after the end.
    val moves = earliest < 100
    Beside(if (moves) Modifier.fillMaxWidth().clearAndSetSemantics {} else Modifier.fillMaxWidth()) {
        Text(name, color = Theme.colors.inkMuted, style = Theme.callout)
        Text(says, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"))
    }
    if (!moves) return@Column
    val at = remember(earliest) { SliderState(place.toFloat(), (99 - earliest).toInt(), trackRange = earliest.toFloat()..100f) }.also { it.value = place.toFloat() }
    Slider(
        at, { move(it.roundToInt().toDouble()) },
        Modifier.fillMaxWidth().semantics {
            contentDescription = name
            stateDescription = says
        },
        colors = SliderDefaults.colors(
            thumbColor = Theme.colors.accent, activeTrackColor = Theme.colors.accent, inactiveTrackColor = Theme.colors.surfaceSunken,
            activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent,
        ),
    )
}
