package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.rules.Percent

/** How far you are, as a line that fills. */
@Composable
fun ProgressLine(percent: Double, modifier: Modifier = Modifier, height: Dp = 4.dp) {
    Box(modifier.fillMaxWidth().height(height).clip(CircleShape).background(Theme.colors.surfaceSunken)) {
        Box(Modifier.fillMaxWidth(Percent.whole(percent) / 100f).height(height).background(Brush.horizontalGradient(Theme.colors.aurora), CircleShape))
    }
}

/** A rating, 1 to 10 halves, on five stars. */
@Composable
fun Stars(rating: Int, modifier: Modifier = Modifier, size: Dp = 16.dp) {
    // Each drawing has a little room around it, so the row starts where what's over it does.
    Row(modifier.offset(x = -size / 8)) {
        for (star in 1..5) Icon(painterResource(starDrawing(rating, star)), null, Modifier.weight(1f, fill = false).size(size), tint = Theme.colors.accent)
    }
}

/** The [star]th of five for a [rating] in halves. */
internal fun starDrawing(rating: Int, star: Int): Int = when {
    rating >= star * 2 -> R.drawable.star_filled
    rating == star * 2 - 1 -> R.drawable.star_half
    else -> R.drawable.star
}
