package live.bookworms.app.design

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import java.util.Collections
import live.bookworms.app.R

/** This near to where the list goes out of sight a dragged row brings on more of it, faster the nearer it is. */
private val Edge = 40.dp

/**
 * Rows you put in order: drag one by its handle, or tap the handle for the same without dragging.
 * TalkBack has these ways on the row itself too. What's dragged to the edge of what [scroll] shows
 * brings on more. A row says [words], and has [end] beside its handle. A tap on it can [open] what it's
 * about. [moved] hears where one was put, and nothing moves while it isn't [enabled]. The handle's menu
 * has what can be done with it [also]. Of a long list only the first are [shown], and its end is still
 * its own. [loose] words have buttons among them and room of their own around them: TalkBack reads them one by one, and moves the row from its handle.
 */
@Composable
fun <T : Any> Arranged(
    ids: () -> List<T>, name: (T) -> String, scroll: ScrollState, arrange: (List<T>) -> Unit, end: @Composable (T) -> Unit = {}, enabled: Boolean = true, open: ((T) -> Unit)? = null, also: (T) -> List<Choice> = { emptyList() }, shown: Int = Int.MAX_VALUE, loose: Boolean = false,
    moved: (id: T, at: Int) -> Unit = { _, _ -> }, words: @Composable (at: Int, id: T) -> Unit,
) {
    val feel = LocalHapticFeedback.current
    val heights = remember { HashMap<T, Int>() }
    val put by rememberUpdatedState(moved)
    fun height(id: T) = heights[id] ?: 0
    var place by remember { mutableStateOf<LayoutCoordinates?>(null) }
    var dragged by remember { mutableStateOf<T?>(null) }
    /** How far the dragged one is from its place. */
    var by by remember { mutableFloatStateOf(0f) }

    /** It takes a neighbor's place once it's over half of it. */
    fun drag(id: T, distance: Float) {
        by += distance
        val order = ArrayList(ids())
        val from = order.indexOf(id)
        if (from < 0) return
        var at = from
        while (at < minOf(order.size, shown) - 1 && by > height(order[at + 1]) / 2f) {
            by -= height(order[at + 1])
            Collections.swap(order, at, ++at)
        }
        while (at > 0 && -by > height(order[at - 1]) / 2f) {
            by += height(order[at - 1])
            Collections.swap(order, at, --at)
        }
        if (at == from) return
        feel.performHapticFeedback(HapticFeedbackType.SegmentTick)
        arrange(order)
    }

    // More of the rows come while one is held at the edge.
    val edge = with(LocalDensity.current) { Edge.toPx() }
    LaunchedEffect(dragged) {
        val id = dragged ?: return@LaunchedEffect
        while (true) {
            withFrameNanos {}
            // It went while it was held.
            if (id !in ids().take(shown)) {
                dragged = null
                break
            }
            val list = place?.takeIf { it.isAttached } ?: continue
            val seen = list.boundsInWindow()
            val rows = ids().take(shown)
            val top = list.positionInWindow().y + rows.takeWhile { it != id }.sumOf(::height) + by
            // Only toward a row it can still pass: what else the page has above and below stays where it is.
            val above = if (id == rows.first()) 0f else minOf(0f, top - seen.top - edge)
            val below = if (id == rows.last()) 0f else maxOf(0f, top + height(id) - seen.bottom + edge)
            val over = above + below
            if (over != 0f) drag(id, scroll.dispatchRawDelta(over.coerceIn(-2 * edge, 2 * edge) / 8))
        }
    }

    val order = ids()
    Column(Modifier.onGloballyPositioned { place = it }) {
        order.take(shown).forEachIndexed { i, id ->
            key(id) {
                val lifted = dragged == id
                Column(
                    Modifier.zIndex(if (lifted) 1f else 0f).graphicsLayer { translationY = if (dragged == id) by else 0f }
                        .onSizeChanged { heights[id] = it.height }.then(if (lifted) Modifier.background(Theme.card.surfaceRaised) else Modifier),
                ) {
                    if (i > 0) RowDivider(if (loose) Modifier else Modifier.padding(horizontal = 16.dp))
                    val ways = if (!enabled) emptyList() else ways(i, order.lastIndex).map { (says, to) ->
                        Choice(says) {
                            arrange((ids() - id).toMutableList().apply { add(to, id) })
                            moved(id, to)
                        }
                    }
                    var from = 0
                    fun letGo() {
                        dragged = null
                        ids().indexOf(id).let { if (it != from) put(id, it) }
                    }
                    Movable(name(id), ways, also(id), alone = order.size == 1, enabled, loose, open?.let { { it(id) } }, { words(i, id) }, { end(id) }, if (!enabled) Modifier else Modifier.pointerInput(id) {
                        detectVerticalDragGestures(
                            onDragStart = {
                                by = 0f
                                dragged = id
                                from = ids().indexOf(id)
                                feel.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                            },
                            // Where it is when something takes the finger away, it stays.
                            onDragEnd = ::letGo, onDragCancel = ::letGo,
                        ) { change, distance ->
                            change.consume()
                            drag(id, distance)
                        }
                    })
                }
            }
        }
    }
}

/** What such a row says: its place, what it is, and a [hint]. */
@Composable
fun InOrder(number: Int, name: String, hint: String, dim: Boolean) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    Text("$number", Modifier.widthIn(min = 16.dp), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(name, color = if (dim) Theme.colors.inkMuted else Theme.colors.ink, style = Theme.body)
        Text(hint, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** Where a row can go from here, and which place that is. */
private fun ways(at: Int, last: Int): List<Pair<String, Int>> = listOfNotNull(
    ("Move up" to at - 1).takeIf { at > 0 },
    ("Move to the top" to 0).takeIf { at > 1 },
    ("Move down" to at + 1).takeIf { at < last },
    ("Move to the end" to last).takeIf { at < last - 1 },
)

@Composable
private fun Movable(name: String, ways: List<Choice>, also: List<Choice>, alone: Boolean, enabled: Boolean, loose: Boolean, tap: (() -> Unit)?, words: @Composable () -> Unit, end: @Composable () -> Unit, handle: Modifier) {
    val beside = @Composable {
        end()
        if (!alone || also.isNotEmpty()) Handle(name, ways + also, enabled, handle)
    }
    if (loose && Theme.largeText) Column(Modifier.fillMaxWidth()) {
        words()
        Row(Modifier.align(Alignment.End)) { beside() }
    } else Row(Modifier.fillMaxWidth().then(if (loose) Modifier else Modifier.padding(start = 16.dp, end = 4.dp)), verticalAlignment = if (loose) Alignment.Top else Alignment.CenterVertically) {
        if (loose) Box(Modifier.weight(1f)) { words() }
        else Box(
            Modifier.weight(1f).then(if (tap == null) Modifier else Modifier.clickable(onClick = tap)).padding(vertical = 12.dp).semantics(mergeDescendants = true) {
                customActions = ways.map { way ->
                    CustomAccessibilityAction(way.label) {
                        way.pick()
                        true
                    }
                }
            },
        ) { words() }
        beside()
    }
}

@Composable
private fun Handle(name: String, choices: List<Choice>, enabled: Boolean, drag: Modifier) = Box {
    var open by remember { mutableStateOf(false) }
    Box(
        Modifier.size(48.dp).clip(CircleShape).clickable(enabled, role = Role.Button) { open = true }.then(drag).semantics { contentDescription = "Move $name" },
        contentAlignment = Alignment.Center,
    ) { Icon(painterResource(R.drawable.handle), null, Modifier.size(24.dp), tint = Theme.colors.inkMuted) }
    ChoiceMenu(open, { open = false }, choices)
}
