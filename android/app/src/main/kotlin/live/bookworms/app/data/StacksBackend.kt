package live.bookworms.app.data

/** Everything the app asks and saves about your stacks, by the rules of [BookBackend]. Which stack a book is in comes with the book ([ShelfRow.stackId]). */
interface StacksBackend {
    /** By the stacks' ids. */
    suspend fun stackNames(): Map<String, String>

    /** The same from the website, which first names those after their books again that you didn't name yourself. It may look their series up. */
    suspend fun automaticStackNames(): Map<String, String>

    /** Into the stack [into], or else into a new one called [name]. Answers its id. */
    suspend fun stackBooks(shelfIds: List<String>, name: String?, into: String?): String

    /** A stack left with one book comes apart. */
    suspend fun unstack(shelfIds: List<String>)

    /** An [automatic] name follows the stack's books: the website keeps it up to date. */
    suspend fun renameStack(id: String, name: String, automatic: Boolean = false)

    /** Its books stay in your library. */
    suspend fun removeStack(id: String)
    suspend fun orderStack(id: String, shelfIds: List<String>)
}
