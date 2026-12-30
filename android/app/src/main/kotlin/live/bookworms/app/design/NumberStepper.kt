package live.bookworms.app.design

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.OutputTransformation
import androidx.compose.foundation.text.input.insert
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.drop
import live.bookworms.app.R
import live.bookworms.rules.Words

/** A number to type, or to change a [step] at a time (NumberStepper on the iPhone). It's null while nothing is typed, and can be beyond its [range], which is said: [low] when it's under it. */
@Composable
fun NumberStepper(name: String, value: Int?, range: IntRange, step: Int = 1, low: String? = null, change: (Int?) -> Unit) {
    val text = rememberTextFieldState(value?.toString().orEmpty())
    val changed by rememberUpdatedState(change)
    val sent = remember { Sent(text.text.toString().toIntOrNull()) }
    // What's typed goes out, and a number from elsewhere comes in. One that only comes back is no news: by then the next digit can be there.
    LaunchedEffect(text) {
        snapshotFlow { text.text.toString() }.drop(1).collect {
            sent.number = it.toIntOrNull()
            changed(sent.number)
        }
    }
    val back = value == sent.number
    LaunchedEffect(value) { if (!back) text.setTextAndPlaceCursorAtEnd(value?.toString().orEmpty()) }
    val press = { by: Int ->
        val to = if (value == null) range.first else (value.toLong() + by).coerceIn(range.first.toLong(), range.last.toLong()).toInt()
        text.setTextAndPlaceCursorAtEnd(to.toString())
        sent.number = to
        change(to)
    }
    val title = @Composable { modifier: Modifier -> Text(name, modifier.clearAndSetSemantics {}, color = Theme.colors.ink) }
    val number = @Composable { modifier: Modifier ->
        Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Press(R.drawable.minus, "Less, $name", value != null && value > range.first) { press(-step) }
            GlassField(
                text, "", Modifier.weight(1f), name = name, wrong = value != null && value !in range, style = Theme.body.copy(textAlign = TextAlign.Center, fontFeatureSettings = "tnum"),
                keyboard = KeyboardOptions(keyboardType = KeyboardType.Number, imeAction = ImeAction.Done), typed = Digits, shown = Commas,
            )
            Press(R.drawable.plus, "More, $name", value == null || value < range.last) { press(step) }
        }
    }
    FormPart(
        wrong = when {
            value == null || value in range -> null
            value > range.last -> "Pick ${Words.formatCount(range.last)} or fewer."
            else -> low ?: "Pick ${Words.formatCount(range.first)} or more."
        },
    ) {
        if (Theme.largeText) {
            title(Modifier)
            number(Modifier.fillMaxWidth())
        } else {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                title(Modifier.weight(1f))
                number(Modifier.width(220.dp))
            }
        }
    }
}

/** The last number that went out. */
private class Sent(var number: Int?)

@Composable
private fun Press(@DrawableRes icon: Int, name: String, enabled: Boolean, press: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).background(Theme.colors.surfaceSunken).clickable(enabled = enabled, role = Role.Button, onClick = press).semantics { contentDescription = name }.alpha(if (enabled) 1f else 0.35f),
    contentAlignment = Alignment.Center,
) { Icon(painterResource(icon), null, Modifier.size(22.dp), tint = Theme.colors.ink) }

/** Up to [most] digits, and nothing else. */
fun digits(most: Int) = InputTransformation {
    val digits = asCharSequence().filter { it in '0'..'9' }.take(most)
    if (digits.length != length) replace(0, length, digits)
}

/** As many as the largest number needs. */
private val Digits = digits(7)

/** 5,000 */
private val Commas = OutputTransformation { for (at in length - 3 downTo 1 step 3) insert(at, ",") }
