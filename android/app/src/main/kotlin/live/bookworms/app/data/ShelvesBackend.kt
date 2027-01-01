package live.bookworms.app.data

import kotlinx.serialization.Serializable

/** A shelf you made yourself. [books] are your copies' ids, in your order. */
@Serializable
data class MyShelf(val id: String, val name: String, val description: String? = null, val books: List<String> = emptyList(), val audience: String = "library", val numbered: Boolean = false)

/** Everything the app asks and saves about the shelves you make yourself, by the rules of [BookBackend]. */
interface ShelvesBackend {
    /** In your order. */
    suspend fun shelves(): List<MyShelf>

    /** Answers its id. */
    suspend fun addShelf(name: String): String
    suspend fun changeShelf(id: String, name: String, description: String?)

    /** Who can see it, by the key of a [live.bookworms.rules.ShelfAudience]. */
    suspend fun changeAudience(id: String, key: String)

    /** Whether its books are numbered, in your order. */
    suspend fun numberShelf(id: String, on: Boolean)

    /** Its books stay in your library. */
    suspend fun removeShelf(id: String)

    /** All or none. Answers the ones that weren't on it yet. */
    suspend fun putOnShelf(id: String, shelfIds: List<String>): List<String>
    suspend fun takeOffShelf(id: String, shelfIds: List<String>)
    suspend fun orderShelves(ids: List<String>)

    /** Your order of the books on one. */
    suspend fun orderBooks(id: String, shelfIds: List<String>)
}
