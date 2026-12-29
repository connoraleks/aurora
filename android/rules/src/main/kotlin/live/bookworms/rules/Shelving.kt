package live.bookworms.rules

/** What adding a book that's already in your library says (src/domain/shelve.ts). */
object Shelving {
    fun notice(was: String?, now: String?): String? = when {
        was.isNullOrEmpty() || now.isNullOrEmpty() -> null
        was == now -> "Already in ${Bookcase.title(now)}."
        was == "finished" && now == "reading" -> "You'd already read this. Moved it to Reading now for a re-read."
        else -> "It was in ${Bookcase.title(was)}. Moved it to ${Bookcase.title(now)}."
    }
}
