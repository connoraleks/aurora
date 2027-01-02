package live.bookworms.app.shell

import androidx.compose.foundation.ScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex

/** Where a page lies, for what on it stays while the rest moves. */
internal class PageFrame {
    var at: LayoutCoordinates? = null
}

internal val LocalPageFrame = staticCompositionLocalOf { PageFrame() }

/** A part of a [SubPage] that [stays in sight][staysInSight], and how many pixels the page has moved on since it stopped. */
internal class InSight {
    internal var past = 0

    /** The page so far back that what comes after it starts right under it. Nothing moves while it still stands in its own place. */
    fun back(scroll: ScrollState) {
        if (past > 0) scroll.dispatchRawDelta(-past.toFloat())
    }
}

/** It moves with the page until it's right under the round buttons, and there it stays, over what moves on. What comes after it has its place all the same. */
@Composable
internal fun Modifier.staysInSight(held: InSight): Modifier {
    val frame = LocalPageFrame.current
    val top = LocalPageRoom.current.calculateTopPadding() + 60.dp
    return zIndex(1f).layout { measurable, constraints ->
        val placed = measurable.measure(constraints)
        layout(placed.width, placed.height) {
            // Asked while it's placed, so it's placed anew whenever the page moves.
            val here = coordinates
            val page = frame.at?.takeIf { it.isAttached }
            held.past = if (here == null || page == null) 0 else (top.roundToPx() - page.localPositionOf(here, Offset.Zero).y.toInt()).coerceAtLeast(0)
            placed.placeRelative(0, held.past)
        }
    }
}
