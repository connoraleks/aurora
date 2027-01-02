package live.bookworms.app.shell

import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntSize
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first

/** A part of a page that can be brought into view, clear of the [tabs]. */
internal class PageAnchor(private val tabs: Float) {
    val bringer = BringIntoViewRequester()
    var size by mutableStateOf<IntSize?>(null)

    suspend fun show() {
        val all = snapshotFlow { size }.filterNotNull().first()
        bringer.bringIntoView(Rect(0f, 0f, all.width.toFloat(), all.height + tabs))
    }
}

@Composable
internal fun rememberPageAnchor(): PageAnchor {
    val tabs = with(LocalDensity.current) { LocalPageRoom.current.calculateBottomPadding().toPx() }
    return remember(tabs) { PageAnchor(tabs) }
}

/** This is that [anchor]. A page that is [startingHere] brings it into view once, when it opens. */
@Composable
internal fun Modifier.anchored(anchor: PageAnchor, startingHere: Boolean = false): Modifier {
    var brought by rememberSaveable { mutableStateOf(!startingHere) }
    LaunchedEffect(Unit) {
        if (!brought) anchor.show()
        brought = true
    }
    return bringIntoViewRequester(anchor.bringer).onSizeChanged { anchor.size = it }
}
