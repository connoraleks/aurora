package live.bookworms.app.library

import androidx.compose.runtime.State
import live.bookworms.app.R
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Choice
import live.bookworms.rules.Words

/** What can be done with your own shelves wherever a book stands. */
class ShelfMoves internal constructor(
    private val known: State<List<MyShelf>?>,
    /** Puts a book on a shelf or takes it off. With `tell` a note says so, for where nothing else shows it. */
    internal val set: (ShelfRow, MyShelf, on: Boolean, tell: Boolean) -> Unit,
    /** The same for a copy that's just been made. */
    internal val put: suspend (copyId: String, MyShelf) -> Outcome,
    /** Asks the name of a new one, which this book then stands on. */
    internal val make: (ShelfRow) -> Unit,
) {
    /** In your order. Null until they're known. */
    internal val all: List<MyShelf>? get() = known.value

    /** "Add to shelf…", with its own list behind it. */
    internal fun choice(row: ShelfRow): Choice? {
        val all = all ?: return null
        val on = all.count { row.id in it.books }
        return Choice(ADD, R.drawable.shelves, apart = true, note = if (on == 0) null else "On ${Words.counted(on, "shelf", "shelves")}", more = {
            all.map { shelf ->
                val here = row.id in shelf.books
                Choice(shelf.name, on = here) { set(row, shelf, !here, true) }
            } + Choice(NEW, R.drawable.plus, apart = all.isNotEmpty()) { make(row) }
        })
    }

    internal companion object {
        const val ADD = "Add to shelf…"
        const val NEW = "New shelf…"
    }
}
