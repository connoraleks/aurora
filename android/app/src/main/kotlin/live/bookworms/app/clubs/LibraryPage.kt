package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.LibraryBook
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Waiting
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.LabeledBook
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.SectionView
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfName
import live.bookworms.app.library.ShelfRoom
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.labeledCovers
import live.bookworms.app.library.line
import live.bookworms.app.library.shelfRoom
import live.bookworms.app.shell.GridPage
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

/** A book in a club's library: one the club [reads][read], now or next, a [free] one, or both. */
internal data class InLibrary(val read: ClubBook?, val free: LibraryBook?) {
    val book: SpaceBook get() = read?.book ?: free!!.book
}

/** Null when it doesn't stand there, or nobody knows. */
internal fun KnownLibrary.find(club: Club?, bookId: String): InLibrary? {
    val here = free ?: return null
    val read = club?.books?.find { it.book.id == bookId }
    val free = here.find { it.book.id == bookId }
    return if (read == null && free == null) null else InLibrary(read, free)
}

/** Your bookcase's boards and their edge. A library has shelves: walnut when your own has none. */
private fun ShelfLook.ofLibrary() = if (style == ShelfStyle.None) ShelfLook(ShelfStyle.Walnut, ShelfBack.None, edge) else this

/**
 * A club's books in one place (ClubLibraryView on the iPhone): those it's reading, which each member
 * has a copy of their own of, and free ones anyone in it can open. A book opens a sheet that says how you'd read it and where everyone is.
 */
@Composable
fun LibraryPage(model: ClubLibraryModel, club: ClubModel, shelf: ShelfModel, me: String, doors: ClubDoors, now: () -> Instant = Instant::now, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    var opened by rememberSaveable { mutableStateOf<String?>(null) }
    var adding by rememberSaveable { mutableStateOf(false) }
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, shelf, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { shelf.load() }
            model.load()
        }
    }
    val its = about.club
    InItsColor(its) {
        WithYourCopies(books) {
            val look = LocalShelfLook.current
            CompositionLocalProvider(LocalShelfLook provides remember(look) { look.ofLibrary() }) {
                val room = shelfRoom(emptyMap())
                GridPage(back, "Club library", again = {
                    coroutineScope {
                        launch { shelf.load(force = true) }
                        model.load()
                    }
                }, end = if (its == null) null else ({ RoundButton(R.drawable.plus, "Add a free book", { adding = true }) })) { width ->
                    val free = known.free
                    when {
                        its == null -> line("no club") { NoClub(about, club::again) }
                        free == null && known.old != null -> line("failed") { NotLoaded(known.old, "the club library") { model.load() } }
                        free == null -> line("waiting") { WhenSlow { Waiting("Loading the club library") } }
                        else -> {
                            known.old?.let { line("old") { OutOfDate(it, Modifier.padding(bottom = 8.dp), whose = "the club's") } }
                            val yours = books.orEmpty().associateBy { it.bookId }
                            val labeled = { book: SpaceBook, label: (ClubLibrary.Copy?) -> ShelfLabel -> yours[book.id].let { LabeledBook(book, label(it?.inClub(me)), glows = it?.status == "reading") } }
                            val reads = its.books.sortedByDescending { it.current }.map { (_, book) -> labeled(book) { ClubLibrary.clubReadLabel(book.title, it) } }
                            section("reads", "The club is reading", reads, room(width), { opened = it }) {
                                EmptyNote("No book picked yet", "The club's next read stands here once an admin chooses it.")
                            }
                            section("free", "Free for everyone", free.map { one -> labeled(one.book) { ClubLibrary.freeBookLabel(one.book.title, it, known.readers(one.book.id), one.editions) } }, room(width), { opened = it }) {
                                EmptyNote("Nothing here yet", "Classics with a free ebook or audiobook that everyone in the club can open.") { SmallPill("Add a free book", { adding = true }, strong = true) }
                            }
                            line("note") { Box(Modifier.padding(top = 12.dp)) { SmallPrint("The club never sees which books you have.") } }
                        }
                    }
                }
            }
            opened?.let { id -> OpenedInLibrary(id, model, known, its, books, me, doors, now) { opened = null } }
            if (adding && its != null) AddFreeBookSheet(model, known) { adding = false }
        }
    }
}

/** A shelf with its name over it, or what goes there [when it's empty][empty]. */
private fun LazyGridScope.section(key: String, title: String, books: List<LabeledBook>, room: ShelfRoom, open: (bookId: String) -> Unit, empty: @Composable () -> Unit) {
    line("$key name") { ShelfName(SectionView(key, title, if (books.isEmpty()) "" else Words.counted(books.size, "book"), emptyList())) }
    if (books.isEmpty()) line("$key empty", empty) else labeledCovers(key, books, room) { open(it.book.id) }
}
