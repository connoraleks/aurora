package live.bookworms.app.library

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.Keepsake

/** How to say what a carried book would do, and what does it. */
internal class Carrying(
    val inList: Boolean, /** Your shelves, which come to the top while a book is carried. */ val shelves: List<ShelfCount>,
    /** They're in a stack, which they can leave. */ val inStack: Boolean = false,
    /** For keepsakes, where they can be carried. */ val stand: (Keepsake, SectionView, beside: Stands?, after: Boolean) -> Drop.Stand? = { _, _, _, _ -> null }, val set: (Drop.Stand) -> Unit = {},
    val decide: (ShelfRow, Spot, x: Double, y: Double) -> Drop?, val let: (Drop, ShelfRow) -> Unit,
)

/**
 * A page whose books can be held and carried ([carrying], or they can't now). It draws the carried
 * one and where it would go, and brings on more of the [grid] when it's held near an edge.
 */
@Composable
internal fun DragArea(grid: LazyGridState, carrying: Carrying?, content: @Composable () -> Unit) {
    val drag = remember { BookDrag() }
    val now by rememberUpdatedState(carrying)
    val room = LocalPageRoom.current
    val density = LocalDensity.current
    val touch = LocalHapticFeedback.current
    drag.inList = carrying?.inList == true
    drag.gap = with(density) { 8.dp.toPx() }
    drag.mirrored = LocalLayoutDirection.current == LayoutDirection.Rtl
    drag.stand = { keepsake, section, beside, after -> now?.stand?.invoke(keepsake, section, beside, after) }
    drag.decide = { row, spot, x, y -> now?.decide?.invoke(row, spot, x, y) }
    Box(
        Modifier.fillMaxSize().clipToBounds()
            .onPlaced {
                drag.page = it
                drag.clear = with(density) { Rect(0f, room.calculateTopPadding().toPx(), it.size.width.toFloat(), it.size.height - room.calculateBottomPadding().toPx()) }
            }
            // A finger that stops the page as it goes on by itself is there to scroll.
            .pointerInput(drag, grid) { carries(drag, { now != null && !grid.isScrollInProgress }, { touch.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate) }) { drop, what ->
                if (what is Carried.Book) now?.let?.invoke(drop, what.row) else if (drop is Drop.Stand) now?.set?.invoke(drop)
            } },
    ) {
        CompositionLocalProvider(LocalBookDrag provides drag) {
            content()
            drag.carried?.let { InTheAir(drag, it, grid, carrying?.shelves.orEmpty().takeIf { _ -> it is Carried.Book }.orEmpty(), carrying?.inStack == true) }
        }
    }
}

@Composable
private fun BoxScope.InTheAir(drag: BookDrag, what: Carried, grid: LazyGridState, shelves: List<ShelfCount>, inStack: Boolean) {
    val names = rememberScrollState()
    val density = LocalDensity.current
    val touch = LocalHapticFeedback.current
    MovesOn(drag, { drag.paceDown(with(density) { Edge.toPx() }) }, grid::canGo) { grid.scrollBy(it) }
    MovesOn(drag, { drag.paceAlong(with(density) { 40.dp.toPx() }) }, names::canGo, wait = 400) { names.scrollBy(it) }
    LaunchedEffect(drag, grid) { snapshotFlow { grid.layoutInfo }.collect { drag.look() } }
    LaunchedEffect(drag) { snapshotFlow { drag.over?.drop }.collect { if (it != null) touch.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick) } }
    val accent = Theme.colors.accent
    var tall by remember { mutableIntStateOf(0) }
    if (shelves.isNotEmpty()) ShelfNames(drag, shelves, names)
    if (inStack) WayOut(drag)
    Box(
        Modifier.align(AbsoluteAlignment.TopLeft).absoluteOffset {
            // Around the finger, but never over the words it's on.
            val up = if (drag.barBounds()?.contains(drag.at) == true) -28.dp.toPx() else if (drag.over?.drop == Drop.Out) tall + 36.dp.toPx() else if (what is Carried.Keep) tall * 0.7f else Cover.toPx() * 1.1f
            IntOffset((drag.at.x - Cover.toPx() / 2).roundToInt(), (drag.at.y - up).roundToInt())
        }.width(Cover).onSizeChanged { tall = it.height }.alpha(0.9f).clearAndSetSemantics { testTag = "carried" },
        Alignment.TopCenter,
    ) {
        when (what) {
            is Carried.Book -> drag.face?.invoke() ?: what.row.run { BookCover(book.title, book.authors.firstOrNull(), coverUrl) }
            is Carried.Keep -> KeepsakeStanding(what.keepsake, Cover)
        }
    }
    // Over the cover, which would hide a bar between two books.
    Box(Modifier.fillMaxSize().drawBehind { drag.over?.mark?.let { mark(it, accent) } })
}

private val Cover = 84.dp

/** This near to the top or the bottom the page moves on. */
private val Edge = 88.dp

/** Pages of a finger's height a second, more the nearer to the edge. */
private const val FASTEST = 14f

private fun LazyGridState.canGo(by: Float) = if (by > 0) canScrollForward else canScrollBackward
private fun ScrollState.canGo(by: Float) = if (by > 0) canScrollForward else canScrollBackward

/** How fast the page goes on under the finger, in pixels a second. */
private fun BookDrag.paceDown(edge: Float): Float {
    val bar = barBounds()
    if (bar?.contains(at) == true) return 0f
    val top = maxOf(clear.top, bar?.bottom ?: 0f) + edge
    val foot = footBounds()
    if (foot?.contains(at) == true) return 0f
    val bottom = minOf(clear.bottom, foot?.top ?: clear.bottom) - edge
    return when {
        at.y > bottom -> ((at.y - bottom) / edge).coerceIn(0.1f, 1f) * FASTEST * edge
        at.y < top -> -((top - at.y) / edge).coerceIn(0.1f, 1f) * FASTEST * edge
        else -> 0f
    }
}

/** The same for the names in the bar, slower: they're aimed at. */
private fun BookDrag.paceAlong(edge: Float): Float {
    val bar = barBounds()?.takeIf { it.contains(at) } ?: return 0f
    return when {
        at.x > bar.right - edge -> ((at.x - bar.right + edge) / edge).coerceIn(0.2f, 1f) * 12 * edge
        at.x < bar.left + edge -> -((bar.left + edge - at.x) / edge).coerceIn(0.2f, 1f) * 12 * edge
        else -> 0f
    }
}

/** Goes on for as long as the finger stays there and there's more, once it's been there for [wait] milliseconds. */
@Composable
private fun MovesOn(drag: BookDrag, pace: () -> Float, can: (Float) -> Boolean, wait: Long = 0, by: suspend (Float) -> Unit) = LaunchedEffect(drag) {
    snapshotFlow { pace().let { it != 0f && can(it) } }.collectLatest { goes ->
        if (!goes) return@collectLatest
        delay(wait)
        var last = withFrameNanos { it }
        while (true) {
            val now = withFrameNanos { it }
            by(pace() * ((now - last) / 1e9f).coerceAtMost(0.05f))
            last = now
            drag.look()
        }
    }
}

/** "Add to", and your shelves by name. */
@Composable
private fun BoxScope.ShelfNames(drag: BookDrag, shelves: List<ShelfCount>, scroll: ScrollState) = OnCard {
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val shape = RoundedCornerShape(26.dp)
    Row(
        Modifier.align(Alignment.TopCenter).fillMaxWidth().padding(start = room.calculateStartPadding(direction) - 10.dp, end = room.calculateEndPadding(direction) - 10.dp, top = room.calculateTopPadding() + 6.dp)
            .floating(shape).clip(shape).onPlaced { drag.bar = it }.horizontalScroll(scroll).padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("Add to", Modifier.padding(end = 4.dp), color = Theme.colors.inkMuted, style = Theme.callout)
        for (shelf in shelves) {
            val spot = Spot.Pill(shelf.id, shelf.name)
            val on = drag.over?.spot == spot
            val pill = RoundedCornerShape(24.dp)
            Box(
                Modifier.spot(spot).heightIn(min = 48.dp).clip(pill).then(if (on) Modifier.background(Theme.colors.primary) else Modifier).border(1.5.dp, if (on) Theme.colors.primary else Theme.colors.lineStrong, pill).padding(horizontal = 16.dp, vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) { Text(shelf.name, color = if (on) Theme.colors.primaryInk else Theme.colors.ink, maxLines = 1, style = Theme.body.copy(fontWeight = FontWeight.Medium)) }
        }
    }
}

/** A place along the bottom to let a stack's book go. */
@Composable
private fun BoxScope.WayOut(drag: BookDrag) = OnCard {
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val on = drag.over?.drop == Drop.Out
    val shape = RoundedCornerShape(32.dp)
    Row(
        Modifier.align(Alignment.BottomCenter).padding(start = room.calculateStartPadding(direction), end = room.calculateEndPadding(direction), bottom = room.calculateBottomPadding() + 12.dp).widthIn(max = 420.dp).fillMaxWidth()
            .floating(shape).clip(shape).onPlaced { drag.foot = it }.then(if (on) Modifier.background(Theme.colors.primary) else Modifier).heightIn(min = 64.dp).padding(horizontal = 20.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically,
    ) {
        val ink = if (on) Theme.colors.primaryInk else Theme.colors.ink
        TextIcon(R.drawable.unstack, 22.dp, ink)
        Text("Take out of the stack", color = ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
}

private fun DrawScope.mark(mark: Mark, color: Color) = when (mark) {
    is Mark.Gap -> {
        val half = 2.dp.toPx()
        val at = mark.at.inflate(half)
        // It shows on a light cover as well as on the page.
        drawRoundRect(Color.White.copy(alpha = 0.7f), at.inflate(1.dp.toPx()).topLeft, at.inflate(1.dp.toPx()).size, CornerRadius(half + 1.dp.toPx()))
        drawRoundRect(color, at.topLeft, at.size, CornerRadius(half))
    }
    is Mark.Around -> mark.at.inflate(3.dp.toPx()).let { drawRoundRect(color, it.topLeft, it.size, CornerRadius(9.dp.toPx()), Stroke(3.dp.toPx())) }
    is Mark.Section -> mark.at.inflate(8.dp.toPx()).let {
        drawRoundRect(color.copy(alpha = 0.08f), it.topLeft, it.size, CornerRadius(18.dp.toPx()))
        drawRoundRect(color, it.topLeft, it.size, CornerRadius(18.dp.toPx()), Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx()))))
    }
}
