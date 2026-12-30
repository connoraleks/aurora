package live.bookworms.app.library

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.runtime.saveable.rememberSaveable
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import java.util.Collections
import live.bookworms.app.R
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving

/**
 * Puts your shelves in the order they're listed in (ArrangeShelvesSheet on the iPhone): drag a
 * handle, or tap it for the same without dragging. TalkBack has these ways on the shelf itself too.
 */
@Composable
internal fun ArrangeShelves(shelves: List<ShelfCount>, mine: MyShelves, close: () -> Unit) {
    val known by rememberUpdatedState(shelves)
    var order by rememberSaveable { mutableStateOf(ArrayList(shelves.map { it.id })) }
    // One made meanwhile on another device comes first, as it will once this is saved.
    fun ids(): List<String> = known.map { it.id }.let { all -> all - order.toSet() + order.filter { it in all } }
    val saving = rememberSaving("order of the shelves")
    val scroll = rememberScrollState()
    AppSheet(
        "Reorder shelves",
        close = {
            saving.left(mine.notes::show)
            close()
        },
        done = saving.done(false), action = SheetAction("Save", saving.busy) { saving.run { mine.order(ids()) } }, scroll = scroll,
    ) {
        FormPart("Drag the handles. Friends see your shelves in this order too.", (saving.answer as? Outcome.Failed)?.words) {
            GlassPanel(padding = 0.dp) { Arranged(shelves.associate { it.id to it.name }, ::ids, scroll) { order = ArrayList(it) } }
        }
    }
}

/** This near to where the list goes out of sight a dragged shelf brings on more of it, faster the nearer it is. */
private val Edge = 40.dp

@Composable
private fun Arranged(names: Map<String, String>, ids: () -> List<String>, scroll: ScrollState, arrange: (List<String>) -> Unit) {
    val feel = LocalHapticFeedback.current
    val heights = remember { HashMap<String, Int>() }
    fun height(id: String) = heights[id] ?: 0
    var place by remember { mutableStateOf<LayoutCoordinates?>(null) }
    var dragged by remember { mutableStateOf<String?>(null) }
    /** How far the dragged one is from its place. */
    var by by remember { mutableFloatStateOf(0f) }

    /** It takes a neighbor's place once it's over half of it. */
    fun drag(id: String, distance: Float) {
        by += distance
        val order = ArrayList(ids())
        val from = order.indexOf(id)
        if (from < 0) return
        var at = from
        while (at < order.lastIndex && by > height(order[at + 1]) / 2f) {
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

    // More of the shelves come while one is held at the edge.
    val edge = with(LocalDensity.current) { Edge.toPx() }
    LaunchedEffect(dragged) {
        val id = dragged ?: return@LaunchedEffect
        while (true) {
            withFrameNanos {}
            val list = place?.takeIf { it.isAttached } ?: continue
            val seen = list.boundsInWindow()
            val top = list.positionInWindow().y + ids().takeWhile { it != id }.sumOf(::height) + by
            val over = minOf(0f, top - seen.top - edge) + maxOf(0f, top + height(id) - seen.bottom + edge)
            if (over != 0f) drag(id, scroll.dispatchRawDelta(over.coerceIn(-2 * edge, 2 * edge) / 8))
        }
    }

    val order = ids()
    Column(Modifier.onGloballyPositioned { place = it }) {
        order.forEachIndexed { i, id ->
            key(id) {
                val lifted = dragged == id
                Column(
                    Modifier.zIndex(if (lifted) 1f else 0f).graphicsLayer { translationY = if (dragged == id) by else 0f }
                        .onSizeChanged { heights[id] = it.height }.then(if (lifted) Modifier.background(Theme.card.surfaceRaised) else Modifier),
                ) {
                    if (i > 0) RowDivider(Modifier.padding(horizontal = 16.dp))
                    val ways = ways(i, order.lastIndex).map { (says, to) -> Choice(says) { arrange((ids() - id).toMutableList().apply { add(to, id) }) } }
                    Movable(names[id].orEmpty(), ways, Modifier.pointerInput(id) {
                        detectVerticalDragGestures(
                            onDragStart = {
                                by = 0f
                                dragged = id
                                feel.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                            },
                            onDragEnd = { dragged = null }, onDragCancel = { dragged = null },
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

/** Where a shelf can go from here, and which place that is. */
private fun ways(at: Int, last: Int): List<Pair<String, Int>> = listOfNotNull(
    ("Move up" to at - 1).takeIf { at > 0 },
    ("Move to the top" to 0).takeIf { at > 1 },
    ("Move down" to at + 1).takeIf { at < last },
    ("Move to the end" to last).takeIf { at < last - 1 },
)

@Composable
private fun Movable(name: String, ways: List<Choice>, handle: Modifier) = Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
    var open by remember { mutableStateOf(false) }
    Text(
        name,
        Modifier.weight(1f).padding(vertical = 12.dp).semantics {
            customActions = ways.map { way ->
                CustomAccessibilityAction(way.label) {
                    way.pick()
                    true
                }
            }
        },
        color = Theme.colors.ink, style = Theme.body,
    )
    Box {
        Box(
            Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { open = true }.then(handle).semantics { contentDescription = "Move $name" },
            contentAlignment = Alignment.Center,
        ) { Icon(painterResource(R.drawable.handle), null, Modifier.size(24.dp), tint = Theme.colors.inkMuted) }
        ChoiceMenu(open, { open = false }, ways)
    }
}
