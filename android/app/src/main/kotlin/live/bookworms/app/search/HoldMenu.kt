package live.bookworms.app.search

import androidx.compose.runtime.Composable
import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.app.library.BookMenu
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.recommending
import live.bookworms.rules.Bookcase
import live.bookworms.rules.FoundBook

/**
 * What a book of the catalogs offers when it's held (AddBookMenuItems on the iPhone): straight to its
 * place, or a look at its page, which has all of these as buttons. Once you have shelves of your own
 * it goes on one of those too, and on Want to read.
 */
@Composable
internal fun addingChoices(book: FoundBook, moves: CatalogMoves): List<Choice> = addingChoices(book, moves, LocalBookMenu.current)

/** The same with this [menu] to do it, and an [extra] one. Where a tap [sees] the book already, that isn't offered again. */
internal fun addingChoices(book: FoundBook, moves: CatalogMoves, menu: BookMenu?, sees: Boolean = true, extra: Choice? = null): List<Choice> {
    val shelves = menu?.shelves?.takeIf { !it.all.isNullOrEmpty() }
    return listOfNotNull(
        Choice(Bookcase.title("want_to_read"), R.drawable.bookmark) { moves.add(book, "want_to_read") },
        Choice(Bookcase.title("reading"), R.drawable.book) { moves.add(book, "reading") },
        Choice(Bookcase.title("finished"), R.drawable.check) { moves.add(book, "finished") },
        shelves?.let { own ->
            Choice("Add to a shelf…", R.drawable.shelves, more = { own.all.orEmpty().map { on -> Choice(on.name) { moves.add(book, "want_to_read") { copy -> own.put(copy, on) } } } })
        },
        menu?.let { recommending(apart = true) { it.recommendFound(book) } },
        Choice("See the book", R.drawable.info, apart = menu == null) { moves.open(book) }.takeIf { sees },
        extra,
        Choice("Share", R.drawable.share) { moves.share(book) },
    )
}
