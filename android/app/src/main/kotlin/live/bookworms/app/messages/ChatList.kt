package live.bookworms.app.messages

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animate
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import live.bookworms.app.design.Choice
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatRow
import live.bookworms.rules.ChatRows

/** A line of a chat on its page. */
private sealed interface Line {
    val key: String

    class Row(val row: ChatRow) : Line {
        override val key get() = row.key
    }

    class Going(val one: Outgoing) : Line {
        override val key get() = one.clientId
    }
}

/** How far a swipe pulls the chat aside, to show when each message was sent. */
private val Reach = 56.dp

/**
 * The messages, from the newest up. Whoever reads at the foot goes along with what comes in, and whoever
 * reads further up stays there, also when earlier ones come in over it.
 */
@Composable
internal fun ChatList(model: ChatModel, shown: ChatShown, reader: ChatReader, doors: ChatDoors, choices: (ChatMessage) -> List<Choice>, around: PaddingValues, now: () -> Instant) {
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val lines = remember(shown.said, shown.going) {
        (ChatRows.of(shown.said?.messages.orEmpty(), reader.zone, now()).map { Line.Row(it) } + shown.going.map { Line.Going(it) }).asReversed().distinctBy { it.key }
    }
    val moves = BubbleMoves(doors, choices, model::reveal, model::react) { id ->
        lines.indexOfFirst { it is Line.Row && it.row is ChatRow.Said && it.row.message.id == id }.takeIf { it >= 0 }?.let { at ->
            // In the middle, clear of what floats over both ends.
            { scope.launch { list.animateScrollToItem(at, -list.layoutInfo.viewportSize.height / 3) } }
        }
    }
    val newest = lines.firstOrNull()
    var last by remember { mutableStateOf(newest?.key) }
    LaunchedEffect(newest?.key) {
        if (newest?.key == last) return@LaunchedEffect
        val foot = list.layoutInfo.visibleItemsInfo.firstOrNull()?.key
        val follows = newest is Line.Going || foot == last || list.firstVisibleItemIndex <= 3
        last = newest?.key
        if (follows) list.animateScrollToItem(0)
    }
    val behind by remember { derivedStateOf { list.firstVisibleItemIndex > 8 } }
    // As it's laid out with all that is here now: what just came in may have pushed the top out of sight.
    val atTop by remember(lines.size) { derivedStateOf { list.layoutInfo.run { totalItemsCount == lines.size + 1 && visibleItemsInfo.lastOrNull()?.key == START } } }
    LaunchedEffect(atTop, shown.older) { if (atTop && shown.older == Older.More) model.earlier() }

    var pull by remember { mutableFloatStateOf(0f) }
    val pulled by remember { derivedStateOf { pull > 0 } }
    val reach = with(LocalDensity.current) { Reach.toPx() }
    val drag = rememberDraggableState { pull = (pull - it / reach).coerceIn(0f, 1f) }
    Box(Modifier.fillMaxSize()) {
        LazyColumn(
            Modifier.fillMaxSize().draggable(drag, Orientation.Horizontal, onDragStopped = { animate(pull, 0f) { now, _ -> pull = now } }), list, around, reverseLayout = true,
        ) {
            items(lines, { it.key }) { line ->
                Box(Modifier.fillMaxWidth().graphicsLayer { translationX = -pull * reach }) {
                    when (line) {
                        is Line.Going -> OutgoingRow(line.one, reader, moves, { model.again(line.one) }) { model.drop(line.one) }
                        is Line.Row -> when (val row = line.row) {
                            is ChatRow.Time -> TimeLabel(row.label)
                            is ChatRow.Said -> {
                                if (row.message.isEvent) EventLine(row.message, reader, doors) else MessageRow(row.message, row.first, shown.cards, reader, moves)
                                if (pulled) SentAt(reader.time(row.message), Modifier.matchParentSize()) { pull }
                            }
                        }
                    }
                }
            }
            item(START) { Start(shown) { scope.launch { model.earlier() } } }
        }
        AnimatedVisibility(behind, Modifier.align(Alignment.BottomCenter).padding(bottom = around.calculateBottomPadding()), enter = fadeIn(), exit = fadeOut()) {
            OnCard { Box(Modifier.reaching()) { Box(Modifier.seen().floating(CircleShape)) { TextButton("Latest messages", { scope.launch { list.animateScrollToItem(0) } }, Modifier.padding(horizontal = 18.dp), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold)) } } }
        }
    }
}

private const val START = "start"

/** Just past the end of the line, until the chat is pulled aside. */
@Composable
private fun SentAt(time: String, modifier: Modifier, pull: () -> Float) = Box(modifier, contentAlignment = Alignment.CenterEnd) {
    val now = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(now.density, now.fontScale.coerceAtMost(1.2f))) {
        Text(
            time,
            Modifier.layout { words, _ ->
                val placed = words.measure(Constraints())
                layout(0, placed.height) { placed.place(8.dp.roundToPx(), 0) }
            }.graphicsLayer { alpha = pull() }.semantics { hideFromAccessibility() },
            color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote.copy(fontSize = 12.sp),
        )
    }
}

/** Over the oldest that's here: a way to the ones before it, or how it all began. */
@Composable
private fun Start(shown: ChatShown, earlier: () -> Unit) = Box(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
    if (shown.older != Older.None) SmallPill(if (shown.older == Older.Asking) "Loading…" else "Earlier messages", earlier, enabled = shown.older != Older.Asking)
    else shown.conversation?.let { Text("${Chat.intro(it)} Tap a message to react, reply or report it.", Modifier.padding(horizontal = 20.dp), color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote) }
}
