package live.bookworms.app.shell

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.notifications.HeadButtons

/** The room a tab's page leaves at its edges, for the phone's own bars and the app's tabs. A page scrolls under them. */
val LocalPageRoom = staticCompositionLocalOf { PaddingValues() }

/** The name at the top of a tab. */
@Composable
fun PageTitle(words: String, modifier: Modifier = Modifier) =
    Text(words, modifier.semantics { heading() }, style = TextStyle(fontSize = 33.sp, lineHeight = 40.sp, fontWeight = FontWeight.Bold))

/** With the bell and the way to Settings at its end, after what else the tab has there. They stand over it where there's no room beside it. */
@Composable
fun TabTitle(words: String, modifier: Modifier = Modifier, more: @Composable () -> Unit = {}) = Headed(modifier, { PageTitle(words) }) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        more()
        HeadButtons()
    }
}

@Composable
internal fun Headed(modifier: Modifier = Modifier, name: @Composable () -> Unit, buttons: @Composable () -> Unit) = Layout({ Box { name() }; Box { buttons() } }, modifier.fillMaxWidth()) { (name, buttons), room ->
    val gap = 12.dp.roundToPx()
    val ends = buttons.measure(Constraints(maxWidth = room.maxWidth))
    val beside = name.maxIntrinsicWidth(Constraints.Infinity) + gap + ends.width <= room.maxWidth
    val named = name.measure(Constraints(maxWidth = if (beside) room.maxWidth - gap - ends.width else room.maxWidth))
    val height = if (beside) maxOf(named.height, ends.height) else ends.height + 4.dp.roundToPx() + named.height
    layout(room.maxWidth, height) {
        ends.placeRelative(room.maxWidth - ends.width, if (beside) (height - ends.height) / 2 else 0)
        named.placeRelative(0, if (beside) (height - named.height) / 2 else height - named.height)
    }
}
