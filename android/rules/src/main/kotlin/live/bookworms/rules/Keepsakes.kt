package live.bookworms.rules

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

/**
 * A small thing that stands among your books (src/domain/shelf-look.ts). Each comes with a stamp, once
 * you've reached its first [goal]. The bookends were one until they were split, so the right one is the
 * older of them.
 */
enum class Keepsake(val key: String, val label: String, val stamp: String, val stampName: String, val goal: String) {
    BookendLeft("bookend_left", "Left bookend", "beginnings", "Beginnings", "Start your first book"),
    Bookends("bookends", "Right bookend", "bookworm", "Bookworm", "Finish your first book"),
    Plant("plant", "Plant", "on_a_roll", "On a roll", "Read 7 days in a row"),
    Candle("candle", "Candle", "page_turner", "Page turner", "Read 1,000 pages, in any format"),
    Mug("mug", "Mug", "ready_for_book_club", "Ready for book club", "Finish the club read before the meeting"),
    Hourglass("hourglass", "Hourglass", "time_traveller", "Time traveler", "Finish a book first published before 1900"),
    Globe("globe", "Globe", "explorer", "Explorer", "Finish books in 5 different genres"),
    Inkwell("inkwell", "Inkwell", "critic", "Critic", "Write your first review"),
    Trophy("trophy", "Trophy", "goal_getter", "Goal getter", "Reach your yearly reading goal"),
    Cat("cat", "Cat", "regular", "Regular", "Read on 5 days a week, 4 weeks"),
    Tome("tome", "Tome", "doorstopper", "Doorstopper", "Finish a book of 600 pages or more"),
    ;

    val art: List<KeepsakeArt.Layer> get() = KeepsakeArt.of(this)

    /** What TalkBack says of it. */
    val says: String get() = "$label, a keepsake from the $stampName stamp"

    /** How tall its drawing is, in widths of it: from the highest point of its paths down to the board. */
    val tall: Double by lazy {
        val top = art.minOf { layer -> number.findAll(layer.path).map { it.value.toDouble() }.filterIndexed { i, _ -> i % 2 == 1 }.min() - if (layer.stroke == null) 0.0 else (layer.width ?: 0.0) / 2 }
        (KeepsakeArt.TALL - min(top, KeepsakeArt.TALL)) / KeepsakeArt.WIDE
    }

    companion object {
        private val number = Regex("""-?\d+(?:\.\d+)?""")

        fun of(key: String?): Keepsake? = entries.find { it.key == key }
    }
}

/**
 * Where a keepsake was moved to: a [section] of the bookcase by its key, and there in front of a book,
 * which is the one of a copy's id or, for one you don't have, the book's. Without that, or once it has
 * left, it stands after the last. [order] is its place among the keepsakes in the same gap.
 */
data class KeepsakeSpot(val section: String, val before: String? = null, val order: Double? = null)

/** Which keepsakes stand where. */
object Keepsakes {
    /** So many can be out at once. */
    const val MOST = 7

    /** How wide one is drawn in a cover's place. */
    const val WIDE = 0.82
    private const val LONGEST_SECTION = 200
    private const val LONGEST_ID = 64
    private const val FARTHEST = 1000.0

    /** As it's stored: the ones we know, none twice. */
    fun clean(stored: JsonElement?): List<Keepsake> = (stored as? JsonArray).orEmpty().mapNotNull { Keepsake.of(it.text) }.distinct().take(MOST)

    fun cleanSpots(stored: JsonElement?): Map<Keepsake, KeepsakeSpot> =
        (stored as? JsonObject).orEmpty().entries.mapNotNull { (key, spot) -> Keepsake.of(key)?.let { keepsake -> cleanSpot(spot)?.let { keepsake to it } } }.toMap()

    private fun cleanSpot(stored: JsonElement): KeepsakeSpot? {
        if (stored !is JsonObject) return null
        val section = stored["section"].text?.takeIf { it.length in 1..LONGEST_SECTION } ?: return null
        val order = (stored["order"] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
        return KeepsakeSpot(section, stored["before"].text?.takeIf { it.length in 1..LONGEST_ID }?.lowercase(), order?.takeIf { abs(it) <= FARTHEST })
    }

    private val JsonElement?.text: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

    /** To store them. */
    fun json(spots: Map<Keepsake, KeepsakeSpot>): JsonObject = buildJsonObject {
        for ((keepsake, spot) in spots) {
            put(
                keepsake.key,
                buildJsonObject {
                    put("section", JsonPrimitive(spot.section))
                    spot.before?.let { put("before", JsonPrimitive(it)) }
                    spot.order?.let { put("order", JsonPrimitive(it)) }
                },
            )
        }
    }

    /** The ones that come with these [stamps]. */
    fun earned(stamps: Collection<String>): List<Keepsake> = Keepsake.entries.filter { it.stamp in stamps }

    sealed interface Toggled {
        data class Out(val keepsakes: List<Keepsake>) : Toggled
        data class Refused(val why: String) : Toggled
    }

    /** Sets one out, or puts it away when it is. */
    fun toggled(out: List<Keepsake>, keepsake: Keepsake, earned: List<Keepsake>): Toggled = when {
        keepsake in out -> Toggled.Out(out - keepsake)
        keepsake !in earned -> Toggled.Refused("${keepsake.label} comes with the ${keepsake.stampName} stamp: ${keepsake.goal.lowercase()}.")
        out.size >= MOST -> Toggled.Refused("You can set out $MOST keepsakes. Put one away first.")
        else -> Toggled.Out(out + keepsake)
    }

    /**
     * The keys to store when you made [before] into [look], while the account has [now]. What was put away
     * elsewhere meanwhile stays away, and what was set out there, or by a newer version, comes after yours.
     */
    fun merged(now: List<String>, before: List<Keepsake>, look: List<Keepsake>): List<String> {
        val yours = look.filter { it.key in now || it !in before }.map { it.key }
        val had = before.map { it.key }
        return (yours + now.filter { it !in had && it !in yours }).take(MOST)
    }

    /** The same with the ones this version knows, to show. */
    fun shown(now: List<Keepsake>, before: List<Keepsake>, look: List<Keepsake>): List<Keepsake> = merged(now.map { it.key }, before, look).mapNotNull(Keepsake::of)

    /** Its place in the order they were set out. Two bookends share the earlier of theirs, so that a pair nobody moved is dealt to one section. */
    private fun turn(keepsake: Keepsake, out: List<Keepsake>): Int = when (keepsake) {
        Keepsake.BookendLeft, Keepsake.Bookends -> listOf(Keepsake.BookendLeft, Keepsake.Bookends).map(out::indexOf).filter { it >= 0 }.minOrNull() ?: -1
        else -> out.indexOf(keepsake)
    }

    private fun rank(keepsake: Keepsake, section: String, out: List<Keepsake>, spots: Map<Keepsake, KeepsakeSpot>): Double =
        spots[keepsake]?.takeIf { it.section == section }?.order ?: (turn(keepsake, out) - if (keepsake == Keepsake.BookendLeft) 0.25 else 0.0)

    /**
     * Those that stand in each of the [sections], which are the ones with books, in order. One that was
     * moved to a section stands there. The others are dealt out by the order they were set out in, coming
     * back around, so moving one never moves another.
     */
    fun standing(sections: List<String>, out: List<Keepsake>, spots: Map<Keepsake, KeepsakeSpot>): List<List<Keepsake>> {
        if (sections.isEmpty()) return emptyList()
        val on = out.groupBy { keepsake -> spots[keepsake]?.let { sections.indexOf(it.section) }?.takeIf { it >= 0 } ?: (turn(keepsake, out) % sections.size) }
        return sections.mapIndexed { i, section -> on[i].orEmpty().sortedBy { rank(it, section, out, spots) } }
    }

    /**
     * Those of a section that stand before each of its [tiles], given by all their books' ids, and after
     * the last of them. A left bookend nobody moved stands before the first, so a pair holds the books.
     */
    fun gaps(section: String, tiles: List<List<String>>, standing: List<Keepsake>, spots: Map<Keepsake, KeepsakeSpot>): List<List<Keepsake>> {
        val gaps = List(tiles.size + 1) { mutableListOf<Keepsake>() }
        for (keepsake in standing) {
            val spot = spots[keepsake]?.takeIf { it.section == section }
            val at = spot?.before?.let { book -> tiles.indexOfFirst { book in it } }?.takeIf { it >= 0 }
            gaps[at ?: if (keepsake == Keepsake.BookendLeft && spot == null) 0 else tiles.size] += keepsake
        }
        return gaps
    }

    /** Something that stands in a section: a book, a stack or an empty place by its first book's id, or a keepsake. */
    sealed interface Tile {
        data class Book(val id: String) : Tile
        data class Keep(val keepsake: Keepsake) : Tile
    }

    /**
     * The spot of one let go in a section in front of the [at]th of its [tiles], or after them all. They are
     * as drawn, with itself among them when it stands there. Null when that's where it is.
     */
    fun placed(out: List<Keepsake>, spots: Map<Keepsake, KeepsakeSpot>, keepsake: Keepsake, section: String, tiles: List<Tile>, at: Int): KeepsakeSpot? {
        val own = tiles.indexOf(Tile.Keep(keepsake))
        if (own >= 0 && (at == own || at == own + 1)) return null
        val rest = tiles.filterIndexed { i, _ -> i != own }
        val i = if (own in 0..<at) at - 1 else at
        fun neighbor(n: Int) = (rest.getOrNull(n) as? Tile.Keep)?.let { rank(it.keepsake, section, out, spots) }
        val left = neighbor(i - 1)
        val right = neighbor(i)
        val order = when {
            left != null && right != null -> (left + right) / 2
            left != null -> left + 1
            else -> right?.minus(1)
        }
        val book = rest.drop(i).firstNotNullOfOrNull { it as? Tile.Book }
        return KeepsakeSpot(section.take(LONGEST_SECTION), book?.id?.lowercase(), order?.coerceIn(-FARTHEST, FARTHEST))
    }

    internal fun moved(spots: Map<Keepsake, KeepsakeSpot>, keepsake: Keepsake, spot: KeepsakeSpot?): Map<Keepsake, KeepsakeSpot> =
        if (spot == null) spots - keepsake else spots + (keepsake to spot.copy(section = spot.section.take(LONGEST_SECTION)))

    data class Box(val x: Double, val y: Double, val width: Double, val height: Double)

    data class Beside(val index: Int, val after: Boolean)

    /** The nearest of the nearest row to a point, and which half of it. There's no room between them that belongs to none. */
    fun nearest(tiles: List<Box>, x: Double, y: Double): Beside? {
        fun off(at: Double, from: Double, size: Double) = maxOf(from - at, 0.0, at - (from + size))
        val near = tiles.withIndex().minWithOrNull(compareBy({ (_, it) -> off(y, it.y, it.height) }, { (_, it) -> off(x, it.x, it.width) })) ?: return null
        return Beside(near.index, x >= near.value.x + near.value.width / 2)
    }

    /** How tall the place of a row of these alone is, in widths of it: as tall as they need, and no more than a cover. */
    fun stand(keepsakes: List<Keepsake>): Double = round(min(1.5, max(0.5, (keepsakes.maxOfOrNull { it.tall } ?: 0.0) * WIDE + 0.06)) * 100) / 100
}
