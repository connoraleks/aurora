package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.friends.KnownLoans
import live.bookworms.rules.BookKind
import live.bookworms.rules.Bookcase
import live.bookworms.rules.GroupBy
import live.bookworms.rules.InsideOrder
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.LoanKind
import live.bookworms.rules.ShelfOrder

/**
 * What the Library shows of your books, and how. How it's grouped, sorted, shown and folded stays
 * on the phone. What you searched for, narrowed it to and picked only comes back when Android
 * closed the app under you: the screen keeps what [left] says and brings it [back].
 *
 * The books are [shelf]'s, which also knows when there are none. They're laid out away from the
 * main thread, because there can be thousands.
 */
class LibraryModel(
    private val backend: Backend,
    private val shelf: ShelfModel,
    private val tags: TagStore,
    private val mine: StateFlow<List<MyShelf>?>,
    /** Your stacks' names. */
    private val stacks: StateFlow<Map<String, String>?>,
    private val copies: SavedCopies,
    private val userId: String,
    private val aside: CoroutineContext = Dispatchers.Default,
    /** What you lend and borrow fills two shelves of its own. */
    private val loans: StateFlow<KnownLoans> = MutableStateFlow(KnownLoans()),
    private val today: () -> String = { LocalDate.now().toString() },
) : ViewModel() {
    /** How you left it. */
    @Serializable
    private data class Kept(val arrangement: String? = null, val layout: String? = null, val folded: List<String> = emptyList(), val shelfOrder: String? = null)

    /** What's open. */
    @Serializable
    private data class Left(val words: String? = null, val status: String? = null, val kind: String? = null, val tag: String? = null, val picked: Set<String>? = null, val shelf: String? = null, val loan: LoanKind? = null)

    private val typed = MutableStateFlow<String?>(null)

    /** What's in the search box. Null when it's closed. */
    val words: StateFlow<String?> = typed.asStateFlow()

    private val asked = MutableStateFlow(Asked())

    private val now = MutableStateFlow<LibraryView?>(null)

    /** Null until your books are known. */
    val view: StateFlow<LibraryView?> = now.asStateFlow()

    /** Covers, spines or a list, known before your books are. */
    val layout: StateFlow<Layout> = asked.map { it.layout }.stateIn(viewModelScope, SharingStarted.Eagerly, Layout.Covers)

    private var writing: Job? = null

    init {
        viewModelScope.launch {
            // How you left it first, or the shelves would jump.
            copies.read(userId, COPY, Kept.serializer())?.let { kept ->
                asked.update {
                    it.copy(
                        arrangement = LibraryArrangement.parse(kept.arrangement), layout = Layout.entries.find { way -> way.key == kept.layout } ?: Layout.Covers, folded = kept.folded,
                        shelfOrder = ShelfOrder.of(kept.shelfOrder),
                    )
                }
            }
            launch { shelf.books.collect { rows -> asked.update { it.copy(rows = rows) } } }
            launch { stacks.collect { names -> asked.update { it.copy(stacks = names.orEmpty()) } } }
            launch { tags.index.collect { index -> asked.update { it.copy(tags = index) } } }
            launch {
                mine.collect { shelves ->
                    // One that isn't yours anymore closes. A new one may be asked for before it's here.
                    asked.update { it.copy(shelves = shelves, shelf = it.shelf?.takeIf { id -> shelves == null || shelves.any { shelf -> shelf.id == id } }) }
                }
            }
            launch { loans.collect { known -> asked.update { it.copy(loans = known) } } }
            val layouter = Layouter()
            asked.collect { all ->
                val view = all.rows?.let { rows -> withContext(aside) { layouter.view(all, rows, today()) } }
                now.value = view
                // No book has that tag anymore, and it doesn't come back with the next one that does.
                if (view != null && all.tags != null && all.tag != null && view.tag == null) tag(null)
                // Its last book left it, so the shelf is gone. Until it's known what's on it, it may come.
                if (view != null && all.loan != null && view.loan == null && all.loans.knows(all.loan)) asked.update { if (it.loan == all.loan) it.copy(loan = null) else it }
            }
        }
    }

    fun left(): String = asked.value.run { Json.encodeToString(Left(typed.value, status, kind?.key, tag, picked, shelf, loan)) }

    fun back(left: String) {
        val was = Json.decodeFromString<Left>(left)
        type(was.words)
        asked.update { it.copy(status = was.status, kind = BookKind.entries.find { kind -> kind.key == was.kind }, tag = was.tag, picked = was.picked, shelf = was.shelf, loan = was.loan) }
    }

    // Searching and narrowing

    /** Opens the search box too. */
    fun search(words: String) = type(words)
    fun closeSearch() = type(null)

    private fun type(words: String?) {
        typed.value = words
        asked.update { it.copy(query = words.orEmpty()) }
    }

    fun status(status: String?) = asked.update { it.copy(status = status) }
    fun kind(kind: BookKind?) = asked.update { it.copy(kind = kind) }
    fun tag(tag: String?) = asked.update { it.copy(tag = tag) }

    /** Every book again, of your library or of the shelf that's open. */
    fun clear() {
        closeSearch()
        status(null)
        kind(null)
        tag(null)
    }

    /** One of your own shelves alone, or your whole library again. */
    fun openShelf(id: String?) = asked.update { it.copy(shelf = id, loan = null) }

    /** One of the two that fill themselves. */
    fun openLoans(kind: LoanKind) = asked.update { it.copy(shelf = null, loan = kind) }

    /** The one that was open before, unless you went on to another. */
    fun reopenShelf(id: String) = asked.update { if (it.shelf == null && it.loan == null) it.copy(shelf = id) else it }

    /** Every book of yours with this tag, and nothing else in the way. */
    fun openTag(tag: String) {
        done()
        openShelf(null)
        clear()
        tag(tag)
    }

    /** Every book you lend, and nothing else in the way. */
    fun openLending() {
        done()
        clear()
        openLoans(LoanKind.Lending)
    }

    // How it's laid out

    fun arrange(arrangement: LibraryArrangement) = keep { it.copy(arrangement = arrangement.normalized) }
    fun group(by: GroupBy) = keep { it.copy(arrangement = it.arrangement.copy(by = by).normalized) }
    fun stackSeries(on: Boolean) = keep { it.copy(arrangement = it.arrangement.copy(stackSeries = on)) }
    fun sort(order: InsideOrder) = keep { it.copy(arrangement = it.arrangement.copy(order = order).normalized) }

    /** How the books stand on whichever shelf of your own is open. */
    fun sortShelf(order: ShelfOrder) = keep { it.copy(shelfOrder = order) }
    fun show(layout: Layout) = keep { it.copy(layout = layout) }

    /** Folds a shelf, or opens it again. */
    fun fold(key: String) = keep { it.copy(folded = Bookcase.toggleFold(it.folded, key, fold = key !in it.folded)) }

    private fun keep(change: (Asked) -> Asked) {
        asked.update(change)
        val kept = asked.value.run { Kept(arrangement.text, layout.key, folded, shelfOrder.key) }
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, Kept.serializer(), kept) }
    }

    // Picking several

    fun select() = picked { it.orEmpty() }
    fun pick(ids: Set<String>) = picked { all -> all?.let { if (it.containsAll(ids)) it - ids else it + ids } }

    /** All that show, or none of them when all are picked. */
    fun pickAll() {
        val view = now.value ?: return
        val shown = view.sections.flatMap { section -> section.books.map { it.row.id } }.toSet()
        picked { all -> all?.let { if (view.allPicked) it - shown else it + shown } }
    }

    fun done() = picked { null }

    private fun picked(change: (Set<String>?) -> Set<String>?) = asked.update { it.copy(picked = change(it.picked)) }

    // What the shelves need from the catalog

    private var asking: Job? = null

    /** The load of your books whose series were asked for. */
    private var askedFor: Int? = null

    /** The books of your series that you don't have, once for each time your books came. Without them the series still stand. */
    fun findMissing() {
        val load = shelf.loads.value
        if (asked.value.arrangement.by != GroupBy.Series || askedFor == load || asking?.isActive == true) return
        val series = shelf.books.value.orEmpty().mapNotNull { it.book.seriesId }.distinct().take(MOST_SERIES)
        if (series.isEmpty()) return
        asking = viewModelScope.launch {
            val found = try {
                backend.booksOfSeries(series)
            } catch (_: BackendError) {
                return@launch
            }
            askedFor = load
            asked.update { it.copy(inSeries = found) }
        }
    }

    private var finding: Job? = null

    /** Has the genres of books nobody looked up yet found, a few at a time. It goes on when you leave the page. */
    fun findGenres() {
        if (asked.value.arrangement.by != GroupBy.Genre || finding?.isActive == true || shelf.books.value.orEmpty().none { it.book.needsGenre }) return
        asked.update { it.copy(findingGenres = true) }
        finding = viewModelScope.launch {
            try {
                repeat(MOST_TURNS) {
                    val turn = backend.findGenres()
                    if (turn.checked == 0) return@launch
                    shelf.refresh()
                    if (turn.remaining == 0) return@launch
                }
            } catch (_: BackendError) {
                // The next time it's opened it goes on from here.
            } finally {
                asked.update { it.copy(findingGenres = false) }
            }
        }
    }

    private companion object {
        const val COPY = "library view"
        const val MOST_SERIES = 200
        const val MOST_TURNS = 60
    }
}
