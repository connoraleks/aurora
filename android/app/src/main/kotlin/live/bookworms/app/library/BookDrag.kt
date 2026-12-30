package live.bookworms.app.library

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import live.bookworms.app.data.ShelfRow

/** The page's books can be carried. */
internal val LocalBookDrag = compositionLocalOf<BookDrag?> { null }

/** What shows where a carried book would go. */
internal sealed interface Mark {
    /** Beside a book: a bar in the gap. */
    data class Gap(val at: Rect) : Mark

    /** Around the book or the stack it would be stacked with. */
    data class Around(val at: Rect) : Mark

    /** Around as much of a section as shows. */
    data class Section(val at: Rect) : Mark
}

/** A book carried over a page, and what it's over. The places are the page's own. */
@Stable
internal class BookDrag {
    class Place(var spot: Spot, var isCover: Boolean = false, /** To halfway to the next one, in pixels, where that isn't the page's [gap]. */ var gap: Float? = null) {
        var laidOut: LayoutCoordinates? = null

        /** How its book looks in the air. Null is its cover. */
        var face: (@Composable () -> Unit)? = null
    }

    data class Over(val spot: Spot, val drop: Drop, val mark: Mark?)

    /** Null until one is picked up. */
    var carried by mutableStateOf<ShelfRow?>(null)
        private set

    /** What the carried one looks like, when that isn't its cover. */
    var face: (@Composable () -> Unit)? = null
        private set

    /** Where the finger is. */
    var at by mutableStateOf(Offset.Zero)
        private set

    /** What letting go here would do. */
    var over by mutableStateOf<Over?>(null)
        private set

    /** What stands on the page now, and where. */
    val places = LinkedHashSet<Place>()
    var page by mutableStateOf<LayoutCoordinates?>(null)

    /** The bar over the page that also takes a book. */
    var bar by mutableStateOf<LayoutCoordinates?>(null)

    /** "Take out of the stack", under the page. */
    var foot by mutableStateOf<LayoutCoordinates?>(null)

    /** The page between what floats over its top and its bottom. */
    var clear by mutableStateOf(Rect.Zero)
    var inList = false

    /** Room around things, in pixels. */
    var gap = 0f
    var decide: (ShelfRow, Spot, x: Double, y: Double) -> Drop? = { _, _, _, _ -> null }

    private fun placeAt(point: Offset): Place? = places.find { place -> place.row != null && place.bounds()?.contains(point) == true }
    private val Place.row: ShelfRow? get() = ((spot as? Spot.On)?.placed as? Placed.One)?.standing?.row

    fun rowAt(point: Offset): ShelfRow? = placeAt(point)?.row

    fun pick(row: ShelfRow, from: Offset, point: Offset) {
        face = placeAt(from)?.face
        carried = row
        move(point)
    }

    fun move(point: Offset) {
        at = point
        look()
    }

    /** Looks again at what it's over: the page moves under it, and its books change. */
    fun look() {
        val row = carried ?: return
        over = found(row)
    }

    /** What letting go here does, and it's over. */
    fun end(): Drop? {
        look()
        val drop = over?.drop
        carried = null
        over = null
        return drop
    }

    fun barBounds(): Rect? = bar?.let(::bounds)
    fun footBounds(): Rect? = foot?.let(::bounds)

    private fun bounds(of: LayoutCoordinates): Rect? = page?.takeIf { it.isAttached && of.isAttached }?.localBoundingBoxOf(of, clipBounds = false)
    private fun Place.bounds(): Rect? = laidOut?.let(::bounds)

    private fun found(row: ShelfRow): Over? {
        barBounds()?.let { bar ->
            if (bar.contains(at)) {
                val spot = places.find { it.spot !is Spot.On && it.bounds()?.contains(at) == true }?.spot ?: return null
                return decide(row, spot, 0.0, 0.0)?.let { Over(spot, it, null) }
            }
        }
        if (footBounds()?.contains(at) == true) return decide(row, Spot.Out, 0.0, 0.0)?.let { Over(Spot.Out, it, null) }
        if (at.y < clear.top || at.y >= clear.bottom) return null
        val place = places.find { it.spot is Spot.On && it.bounds()?.contains(at) == true }
        val placed = (place?.spot as? Spot.On)?.placed
        val box = if (placed == null) null else place.bounds()?.let { if (place.isCover) Rect(it.left, it.top, it.right, minOf(it.bottom, it.top + it.width * 1.5f)) else it }
        val spot = place?.spot as? Spot.On ?: sectionAt(at.y)?.let { Spot.On(it) } ?: return null
        // What's under a cover belongs to it.
        val drop = if (box == null) decide(row, spot, 0.0, 0.0) else decide(row, spot, ((at.x - box.left) / box.width).toDouble(), ((at.y - box.top) / box.height).toDouble().coerceAtMost(1.0))
        return drop?.let { Over(spot, it, mark(it, box, place?.gap ?: gap)) }
    }

    /** Also right of its last book, and in the room under its books. */
    private fun sectionAt(y: Float): SectionView? = sections().filter { (_, at) -> y >= at.top && y < at.bottom + 3 * gap }.maxByOrNull { (_, at) -> at.top }?.first

    private fun sections(): List<Pair<SectionView, Rect>> = places.mapNotNull { place -> (place.spot as? Spot.On)?.let { spot -> place.bounds()?.let { spot.section to it } } }
        .groupBy { (section) -> section.key }.values
        .map { all -> all.first().first to all.map { it.second }.reduce { a, b -> Rect(minOf(a.left, b.left), minOf(a.top, b.top), maxOf(a.right, b.right), maxOf(a.bottom, b.bottom)) } }

    private fun mark(drop: Drop, box: Rect?, gap: Float): Mark? = when (drop) {
        is Drop.Beside -> box?.let {
            Mark.Gap(
                when {
                    !inList -> (if (drop.after) it.right + gap else it.left - gap).let { x -> Rect(x, it.top, x, it.bottom) }
                    else -> (if (drop.after) it.bottom else it.top).let { y -> Rect(it.left, y, it.right, y) }
                },
            )
        }
        is Drop.Together, is Drop.Into -> box?.let(Mark::Around)
        is Drop.Move -> sectionMark(drop.section)
        is Drop.OnShelf -> drop.section?.let(::sectionMark)
        is Drop.Refused, is Drop.Back, Drop.Out -> null
    }

    private fun sectionMark(section: SectionView): Mark? = sections().find { (of) -> of.key == section.key }?.let { (_, at) -> Mark.Section(at) }
}

/** Something a carried book can be over. A book itself fades while it's carried. */
@Composable
internal fun Modifier.spot(spot: Spot, isCover: Boolean = false, gap: Dp? = null, face: (@Composable () -> Unit)? = null): Modifier {
    val drag = LocalBookDrag.current ?: return this
    val density = LocalDensity.current
    val place = remember { BookDrag.Place(spot, isCover) }
    SideEffect {
        place.spot = spot
        place.isCover = isCover
        place.face = face
        place.gap = gap?.let { with(density) { it.toPx() } }
    }
    DisposableEffect(drag, place) {
        drag.places += place
        onDispose { drag.places -= place }
    }
    val gone = drag.carried?.let { it.id == ((spot as? Spot.On)?.placed as? Placed.One)?.standing?.row?.id } == true
    return onPlaced { place.laidOut = it }.alpha(if (gone) 0.35f else 1f)
}

/**
 * Holding a book opens its menu as ever. A finger that moves on from there carries the book instead,
 * and from then on the page neither scrolls nor taps under it.
 */
internal suspend fun PointerInputScope.carries(drag: BookDrag, on: () -> Boolean, picked: () -> Unit, let: (Drop, ShelfRow) -> Unit) = awaitEachGesture {
    val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
    val row = (if (on()) drag.rowAt(down.position) else null) ?: return@awaitEachGesture
    var from = down.position
    val left = withTimeoutOrNull(viewConfiguration.longPressTimeoutMillis) {
        while (true) {
            val finger = awaitPointerEvent(PointerEventPass.Initial).changes.singleOrNull()
            if (finger == null || !finger.pressed || (finger.position - down.position).getDistance() > viewConfiguration.touchSlop) break
            from = finger.position
        }
        true
    }
    if (left == true) return@awaitEachGesture
    while (true) {
        val finger = awaitPointerEvent(PointerEventPass.Initial).changes.find { it.id == down.id }
        if (finger == null || !finger.pressed) return@awaitEachGesture
        if ((finger.position - from).getDistance() > viewConfiguration.touchSlop) {
            finger.consume()
            drag.pick(row, down.position, finger.position)
            break
        }
    }
    picked()
    var dropped = false
    try {
        while (true) {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            val finger = event.changes.find { it.id == down.id } ?: break
            // The phone took the touch away: that comes as a finger already spoken for that went up.
            if (finger.isConsumed) break
            event.changes.forEach { it.consume() }
            drag.move(finger.position)
            if (finger.changedToUpIgnoreConsumed()) {
                dropped = true
                break
            }
        }
    } finally {
        val drop = drag.end()
        if (dropped && drop != null) let(drop, row)
    }
}
