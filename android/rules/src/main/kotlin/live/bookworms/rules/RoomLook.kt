package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** How a club's room is decorated (src/domain/club-room.ts): the board of its shelves, which it always has, and a keepsake at each end, the first on the left. */
@Serializable
data class RoomLook(val shelf: ShelfStyle = ShelfStyle.Glass, val keepsakes: List<Keepsake> = listOf(Keepsake.Candle, Keepsake.Plant)) {
    /** Each in its column, as the club keeps them. */
    val stored: JsonObject get() = JsonObject(mapOf("room_shelf" to JsonPrimitive(shelf.key), "room_keepsakes" to JsonArray(keepsakes.map { JsonPrimitive(it.key) })))

    /** Puts [keepsake] out, or away. With both places taken, the one that was put out first makes room. */
    fun toggled(keepsake: Keepsake): RoomLook = copy(keepsakes = if (keepsake in keepsakes) keepsakes - keepsake else (keepsakes + keepsake).takeLast(MOST))

    /** What's different here from how it [was], on a room as it's [now]: somebody else may have decorated the rest meanwhile. */
    fun on(now: RoomLook, was: RoomLook) = RoomLook(if (shelf == was.shelf) now.shelf else shelf, if (keepsakes == was.keepsakes) now.keepsakes else keepsakes)

    companion object {
        /** One at each end. */
        const val MOST = 2
        val SHELVES: List<ShelfStyle> = listOf(ShelfStyle.Glass, ShelfStyle.Oak, ShelfStyle.Walnut, ShelfStyle.White)

        /** In every room from the start. */
        private val FREE = setOf(Keepsake.Candle, Keepsake.Plant)

        /** What somebody can set out: what every room has, what's [out] already, and what they've [earned]. */
        fun choices(earned: Collection<Keepsake>, out: Collection<Keepsake>): List<Keepsake> = Keepsake.entries.filter { it in FREE || it in earned || it in out }

        /** As it's stored. What can't be drawn is left out. */
        fun of(shelf: JsonElement?, keepsakes: JsonElement?): RoomLook = RoomLook().let { plain ->
            RoomLook(SHELVES.find { it.key == shelf.text } ?: plain.shelf, if (keepsakes is JsonArray) Keepsakes.clean(keepsakes).take(MOST) else plain.keepsakes)
        }
    }
}

/** The books on a room's top shelf: the [last] one the club finished, and the [others] beside it. */
data class RoomBooks(val last: SpaceBook?, val others: List<SpaceBook>) {
    val isEmpty: Boolean get() = last == null && others.isEmpty()

    companion object {
        private const val PLACES = 3

        /**
         * Only books the club read together: of what it [finished], the latest first. Its [favorite] always has a place.
         * The [current] one is at the top of the page already.
         */
        fun of(current: SpaceBook?, finished: List<SpaceBook>, favorite: String? = null): RoomBooks {
            val taken = HashSet<String>()
            // Another edition of a book is the same one to look at.
            fun fresh(book: SpaceBook): Boolean {
                val title = BookTitles.key(book.title)
                return (book.id !in taken && title !in taken).also { if (it) taken += listOf(book.id, title) }
            }
            current?.let(::fresh)
            val own = finished.filter(::fresh)
            val star = own.drop(PLACES).find { it.id == favorite }
            val shown = if (star == null) own.take(PLACES) else own.take(PLACES - 1) + star
            return RoomBooks(shown.firstOrNull(), shown.drop(1))
        }
    }
}

/** Whose picture hangs in the room, and how many [more] members there are. */
data class Portraits<M>(val members: List<M>, val more: Int) {
    companion object {
        /** The second shelf has so many places, the seals' first. */
        private const val PLACES = 6
        const val SEALS = 2

        fun <M> of(members: List<M>, seals: Int = 0): Portraits<M> {
            val places = PLACES - seals.coerceAtMost(SEALS)
            // "+3" stands in a place of its own.
            val shown = if (members.size > places) members.take(places - 1) else members
            return Portraits(shown, members.size - shown.size)
        }
    }
}
