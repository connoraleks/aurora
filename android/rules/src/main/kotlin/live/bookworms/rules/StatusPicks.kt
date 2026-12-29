package live.bookworms.rules

/**
 * Status picks shown before they're saved (StatusPicks in ShelfModel.swift). For each book: the
 * last status that did save, and how many picks have no answer yet. Two quick picks that both fail
 * end on the saved status, not on the first pick.
 */
class StatusPicks {
    private data class Waiting(val saved: String, val picks: Int)

    private val books = HashMap<String, Waiting>()

    fun isWaiting(id: String): Boolean = id in books

    /** A pick is about to show over [showing], the status on screen now. */
    fun picked(id: String, showing: String) {
        val before = books[id]
        books[id] = Waiting(before?.saved ?: showing, (before?.picks ?: 0) + 1)
    }

    /**
     * A pick was saved, or wasn't. Null while another pick on the book has no answer; else the
     * status to show, the last one that did save.
     */
    fun answered(id: String, status: String, saved: Boolean): String? {
        val before = books[id] ?: return null
        val after = Waiting(if (saved) status else before.saved, before.picks - 1)
        if (after.picks > 0) {
            books[id] = after
            return null
        }
        books.remove(id)
        return after.saved
    }
}
