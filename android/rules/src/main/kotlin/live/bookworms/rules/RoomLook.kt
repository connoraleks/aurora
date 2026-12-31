package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement

/** How a club's room is decorated (src/domain/club-room.ts): the board of its shelves, which it always has, and a keepsake at each end, the first on the left. */
@Serializable
data class RoomLook(val shelf: ShelfStyle = ShelfStyle.Glass, val keepsakes: List<Keepsake> = listOf(Keepsake.Candle, Keepsake.Plant)) {
    companion object {
        /** One at each end. */
        const val MOST = 2

        /** As it's stored. What can't be drawn is left out. */
        fun of(shelf: JsonElement?, keepsakes: JsonElement?): RoomLook = RoomLook().let { plain ->
            RoomLook(ShelfStyle.entries.find { it != ShelfStyle.None && it.key == shelf.text } ?: plain.shelf, if (keepsakes is JsonArray) Keepsakes.clean(keepsakes).take(MOST) else plain.keepsakes)
        }
    }
}

/** The books on a room's top shelf: the [last] one the club finished, and the [others] beside it. */
data class RoomBooks(val last: SpaceBook?, val others: List<SpaceBook>) {
    val isEmpty: Boolean get() = last == null && others.isEmpty()

    companion object {
        private const val PLACES = 3

        /** Of what it [finished], the latest first, and what its members have in common ([shared]). The [current] one is at the top of the page already. */
        fun of(current: SpaceBook?, shared: List<SpaceBook>, finished: List<SpaceBook>): RoomBooks {
            val taken = HashSet<String>()
            // Another edition of a book is the same one to look at.
            fun fresh(book: SpaceBook): Boolean {
                val title = BookTitles.key(book.title)
                return (book.id !in taken && title !in taken).also { if (it) taken += listOf(book.id, title) }
            }
            current?.let(::fresh)
            val done = finished.filter(::fresh)
            return RoomBooks(done.firstOrNull(), (done.drop(1) + shared.filter(::fresh)).take(if (done.isEmpty()) PLACES else PLACES - 1))
        }
    }
}

/** Whose picture hangs in the room, and how many [more] members there are. */
data class Portraits<M>(val members: List<M>, val more: Int) {
    companion object {
        /** The second shelf has so many places, the seals' first. */
        private const val PLACES = 6
        private const val SEALS = 2

        fun <M> of(members: List<M>, seals: Int = 0): Portraits<M> {
            val places = PLACES - seals.coerceAtMost(SEALS)
            // "+3" stands in a place of its own.
            val shown = if (members.size > places) members.take(places - 1) else members
            return Portraits(shown, members.size - shown.size)
        }
    }
}
