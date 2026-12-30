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
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Keepsakes

/** The page's books can be carried. */
internal val LocalBookDrag = compositionLocalOf<BookDrag?> { null }

/** What shows where a carried book would go. */
internal sealed interface Mark {
    /** Beside a book or a keepsake: a bar in the gap. */
    data class Gap(val at: Rect) : Mark

    /** Around the book or the stack it would be stacked with. */
    data class Around(val at: Rect) : Mark

    /** Around as much of a section as shows. */
    data class Section(val at: Rect) : Mark
}

/** What's being carried. */
internal sealed interface Carried {
    data class Book(val row: ShelfRow) : Carried
    data class Keep(val keepsake: Keepsake) : Carried
}

/** A book or a keepsake carried over a page, and what it's over. The places are the page's own. */
@Stable
internal class BookDrag {
    class Place(var spot: Spot, var isCover: Boolean = false, /** How tall it is without its words, in pixels, where that isn't a cover's height. */ var tall: Float? = null, /** To halfway to the next one, in pixels, where that isn't the page's [gap]. */ var gap: Float? = null) {
        var laidOut: LayoutCoordinates? = null

        /** How its book looks in the air. Null is its cover. */
        var face: (@Composable () -> Unit)? = null
    }

    data class Over(val spot: Spot, val drop: Drop, val mark: Mark?)

    /** Null until one is picked up. */
    var carried by mutableStateOf<Carried?>(null)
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

    /** The first of a row stands on the right. */
    var mirrored = false
    var decide: (ShelfRow, Spot, x: Double, y: Double) -> Drop? = { _, _, _, _ -> null }
    var stand: (Keepsake, SectionView, beside: Stands?, after: Boolean) -> Drop? = { _, _, _, _ -> null }

    private fun placeAt(point: Offset): Place? = places.find { place -> place.spot.carries != null && place.bounds()?.contains(point) == true }

    fun at(point: Offset): Carried? = placeAt(point)?.spot?.carries

    fun pick(what: Carried, from: Offset, point: Offset) {
        face = placeAt(from)?.face
        carried = what
        move(point)
    }

    fun move(point: Offset) {
        at = point
        look()
    }

    /** Looks again at what it's over: the page moves under it, and its books change. */
    fun look() {
        over = when (val what = carried ?: return) {
            is Carried.Book -> found(what.row)
            is Carried.Keep -> found(what.keepsake)
        }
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
        val place = under()
        val placed = (place?.spot as? Spot.On)?.placed
        val box = if (placed == null) null else place.box()
        val spot = place?.spot as? Spot.On ?: sectionAt(at.y)?.let { Spot.On(it) } ?: return null
        // What's under a cover belongs to it.
        val drop = if (box == null) decide(row, spot, 0.0, 0.0) else decide(row, spot, ((at.x - box.left) / box.width).toDouble().let { if (mirrored) 1 - it else it }, ((at.y - box.top) / box.height).toDouble().coerceAtMost(1.0))
        return drop?.let { Over(spot, it, mark(it, box, place?.gap ?: gap)) }
    }

    /** A keepsake goes beside what's nearest on the shelf, or to its end when it's on the name. */
    private fun found(keepsake: Keepsake): Over? {
        if (at.y < clear.top || at.y >= clear.bottom) return null
        val on = under()?.spot as? Spot.On
        val section = on?.section ?: sectionAt(at.y) ?: return null
        val drop = if (on != null && on.stands == null) stand(keepsake, section, null, true) else {
            val tiles = places.mapNotNull { place -> (place.spot as? Spot.On)?.takeIf { it.section.key == section.key }?.stands?.let { stands -> place.bounds()?.let { stands to it } } }
            val near = Keepsakes.nearest(tiles.map { (_, it) -> Keepsakes.Box(it.left.toDouble(), it.top.toDouble(), it.width.toDouble(), it.height.toDouble()) }, at.x.toDouble(), at.y.toDouble())
            stand(keepsake, section, near?.let { tiles[it.index].first }, near == null || near.after != mirrored)
        } ?: return null
        val place = (drop as? Drop.Stand)?.beside?.let { beside -> places.find { (it.spot as? Spot.On)?.run { this.section.key == section.key && stands?.key == beside.key } == true } }
        return Over(on ?: Spot.On(section), drop, mark(drop, place?.box(), place?.gap ?: gap))
    }

    private fun under(): Place? = places.find { it.spot is Spot.On && it.bounds()?.contains(at) == true }

    /** Where it stands, without the words under it. */
    private fun Place.box(): Rect? = bounds()?.let { all -> (tall ?: if (isCover) all.width * 1.5f else null)?.let { all.copy(bottom = minOf(all.bottom, all.top + it)) } ?: all }

    /** Also right of its last book, and in the room under its books. */
    private fun sectionAt(y: Float): SectionView? = sections().filter { (_, at) -> y >= at.top && y < at.bottom + 3 * gap }.maxByOrNull { (_, at) -> at.top }?.first

    private fun sections(): List<Pair<SectionView, Rect>> = places.mapNotNull { place -> (place.spot as? Spot.On)?.let { spot -> place.bounds()?.let { spot.section to it } } }
        .groupBy { (section) -> section.key }.values
        .map { all -> all.first().first to all.map { it.second }.reduce { a, b -> Rect(minOf(a.left, b.left), minOf(a.top, b.top), maxOf(a.right, b.right), maxOf(a.bottom, b.bottom)) } }

    private fun mark(drop: Drop, box: Rect?, gap: Float): Mark? = when (drop) {
        is Drop.Beside -> box?.let { bar(it, drop.after, gap) }
        is Drop.Stand -> box?.let { bar(it, drop.after, gap) } ?: sectionMark(drop.section)
        is Drop.Together, is Drop.Into -> box?.let(Mark::Around)
        is Drop.Move -> sectionMark(drop.section)
        is Drop.OnShelf -> drop.section?.let(::sectionMark)
        is Drop.Refused, is Drop.Back, Drop.Out -> null
    }

    private fun bar(box: Rect, after: Boolean, gap: Float) = Mark.Gap(
        when {
            !inList -> (if (after != mirrored) box.right + gap else box.left - gap).let { x -> Rect(x, box.top, x, box.bottom) }
            else -> (if (after) box.bottom else box.top).let { y -> Rect(box.left, y, box.right, y) }
        },
    )

    private fun sectionMark(section: SectionView): Mark? = sections().find { (of) -> of.key == section.key }?.let { (_, at) -> Mark.Section(at) }
}

/** What a finger picks up there. */
private val Spot.carries: Carried? get() = when (val stands = (this as? Spot.On)?.stands) {
    is Stands.Book -> (stands.placed as? Placed.One)?.let { Carried.Book(it.standing.row) }
    is Stands.Keep -> Carried.Keep(stands.keepsake)
    is Stands.Missing, null -> null
}

/** Something a carried book or keepsake can be over. It fades itself while it's carried. */
@Composable
internal fun Modifier.spot(spot: Spot, isCover: Boolean = false, tall: Dp? = null, gap: Dp? = null, face: (@Composable () -> Unit)? = null): Modifier {
    val drag = LocalBookDrag.current ?: return this
    val density = LocalDensity.current
    val place = remember { BookDrag.Place(spot, isCover) }
    SideEffect {
        place.spot = spot
        place.isCover = isCover
        place.face = face
        place.tall = tall?.let { with(density) { it.toPx() } }
        place.gap = gap?.let { with(density) { it.toPx() } }
    }
    DisposableEffect(drag, place) {
        drag.places += place
        onDispose { drag.places -= place }
    }
    val gone = when (val what = drag.carried) {
        is Carried.Book -> (spot.carries as? Carried.Book)?.row?.id == what.row.id
        is Carried.Keep -> spot.carries == what
        null -> false
    }
    return onPlaced { place.laidOut = it }.alpha(if (gone) 0.35f else 1f)
}

/**
 * Holding a book or a keepsake opens its menu as ever. A finger that moves on from there carries it instead,
 * and from then on the page neither scrolls nor taps under it.
 */
internal suspend fun PointerInputScope.carries(drag: BookDrag, on: () -> Boolean, picked: () -> Unit, let: (Drop, Carried) -> Unit) = awaitEachGesture {
    val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
    val what = (if (on()) drag.at(down.position) else null) ?: return@awaitEachGesture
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
            drag.pick(what, down.position, finger.position)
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
        if (dropped && drop != null) let(drop, what)
    }
}
