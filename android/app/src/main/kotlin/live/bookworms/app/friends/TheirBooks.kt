package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.TheirReading
import live.bookworms.app.library.Asked
import live.bookworms.app.library.Layout
import live.bookworms.app.library.Layouter
import live.bookworms.app.library.LibraryView
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.shelfBooks
import live.bookworms.app.library.withKeepsakes
import live.bookworms.rules.BookKind
import live.bookworms.rules.Bookcase
import live.bookworms.rules.ShelfOrder

/** How you look at somebody's bookcase. The rest of how it stands is theirs to choose. */
data class TheirLook(
    val layout: Layout = Layout.Covers,
    /** Their books or their comics alone. */
    val kind: BookKind? = null,
    /** The shelf of theirs that's open, and how its books stand. */
    val shelf: String? = null,
    val order: ShelfOrder = ShelfOrder.Recent,
    val folded: List<String> = emptyList(),
)

/** Their books as others see them. With the dates hidden the database sends others none, and your own page leaves out yours. */
internal val TheirReading.seen: List<ShelfRow> get() = if (bookcase.arranged.showDates) books else books.map { it.copy(finishedOn = null) }

/** Lays somebody's books out as your own Library is, but as they arranged them. */
internal class TheirBooks {
    private val layouter = Layouter()

    /** Its counts are of the [TheirLook.kind] that shows. */
    fun view(reading: TheirReading, look: TheirLook): LibraryView {
        val bookcase = reading.bookcase.arranged
        val asked = Asked(
            kind = look.kind, arrangement = bookcase.arrangement, layout = look.layout, folded = look.folded, shelves = reading.shelves, shelf = look.shelf, shelfOrder = look.order,
            stacks = reading.stacks, pinned = bookcase.pinned,
        )
        val books = reading.seen
        val view = layouter.view(asked, books).withKeepsakes(reading.bookcase.look)
        val kind = look.kind ?: return view
        val these = Bookcase.matches(books.shelfBooks(), "", null, kind).mapTo(HashSet()) { it.id }
        val on = reading.shelves.associate { shelf -> shelf.id to shelf.books.count(these::contains) }
        return view.copy(books = these.size, shelves = view.shelves.map { it.copy(books = on.getValue(it.id)) })
    }
}

/** Your own copy of a book on somebody's page, if you have one. That may be the first page after Android closed the app, so it asks for them. */
@Composable
internal fun rememberYours(shelf: ShelfModel): (bookId: String) -> ShelfRow? {
    val books by shelf.books.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    return remember(books) { books.orEmpty().associateBy { it.bookId }::get }
}
