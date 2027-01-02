package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Theme
import live.bookworms.app.home.twoColumns

private val Gap = 16.dp

/** Cards in two columns where there's room, else the [second] half under the [first]. Each stays what it is when the phone turns. */
@Composable
internal fun Halves(first: @Composable () -> Unit, second: @Composable () -> Unit) {
    val large = Theme.largeText
    Layout({ for (half in listOf(first, second)) Column(verticalArrangement = Arrangement.spacedBy(Gap)) { half() } }) { halves, room ->
        val gap = Gap.roundToPx()
        val beside = twoColumns(room.maxWidth.toDp(), large)
        val wide = if (beside) (room.maxWidth - gap) / 2 else room.maxWidth
        val (one, other) = halves.map { it.measure(Constraints.fixedWidth(wide)) }
        if (beside) layout(room.maxWidth, maxOf(one.height, other.height)) {
            one.placeRelative(0, 0)
            other.placeRelative(room.maxWidth - wide, 0)
        } else {
            val under = one.height + if (one.height > 0 && other.height > 0) gap else 0
            layout(wide, under + other.height) {
                one.placeRelative(0, 0)
                other.placeRelative(0, under)
            }
        }
    }
}
