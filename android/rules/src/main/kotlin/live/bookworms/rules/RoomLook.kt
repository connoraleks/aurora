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

        /** How many books stand there. */
        private const val BOOKS = 6

        /**
         * The books that stand there: only ones the club read together. Of what it [finished] the latest comes first, and its
         * [favorite] always has a place. The one it's [on][current] is on its Reading tab.
         */
        fun books(current: SpaceBook?, finished: List<SpaceBook>, favorite: String? = null): List<SpaceBook> {
            val taken = HashSet<String>()
            current?.let { BookTitles.fresh(it, taken) }
            val own = finished.filter { BookTitles.fresh(it, taken) }
            val star = own.drop(BOOKS).find { it.id == favorite }
            return if (star == null) own.take(BOOKS) else own.take(BOOKS - 1) + star
        }
    }
}
