package live.bookworms.app.search

import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.rules.Bookcase
import live.bookworms.rules.FoundBook

/**
 * What a book of the catalogs offers when it's held (AddBookMenuItems on the iPhone): straight to its
 * place, or a look at its page, which has all of these as buttons. Your shelves join with the Library's.
 */
internal fun addingChoices(book: FoundBook, moves: CatalogMoves): List<Choice> = listOf(
    Choice(Bookcase.title("want_to_read"), R.drawable.bookmark) { moves.add(book, "want_to_read") },
    Choice(Bookcase.title("reading"), R.drawable.book) { moves.add(book, "reading") },
    Choice(Bookcase.title("finished"), R.drawable.check) { moves.add(book, "finished") },
    Choice("See the book", R.drawable.info, apart = true) { moves.open(book) },
    Choice("Share", R.drawable.share) { moves.share(book) },
)
