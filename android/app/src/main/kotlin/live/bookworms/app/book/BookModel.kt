package live.bookworms.app.book

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRatings
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.Collects
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.Ticks
import live.bookworms.app.goals.DayToFinish
import live.bookworms.app.goals.canHaveDay
import live.bookworms.app.goals.finishPlan
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfState
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.GetACopy
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Series
import live.bookworms.rules.TitleSeries

/** What a book's page knows. Your [copy] is there at once, the rest comes when it comes. */
data class BookState(
    /** Null for a book that isn't in your library. */
    val copy: ShelfRow? = null,
    /** The catalog's record. */
    val book: BookRow? = null,
    val details: BookDetails? = null,
    val ratings: BookRatings? = null,
    val collects: Collects? = null,
    /** Where else to have it. Nothing until it's known, and nothing for a comic. */
    val copies: GetACopy? = null,
    /** Your people and this book. Null until all of it was answered once. */
    val readers: BookReaders? = null,
    /** They were asked for and didn't come. */
    val readersFailed: Boolean = false,
    /** Nobody but the one who added a comic changes what kind it is, and nobody at all when a catalog said so. */
    val canSetKind: Boolean = false,
    /** Your entries, the latest first. Null until they're known. */
    val log: List<LogEvent>? = null,
    val estimate: FinishEstimate? = null,
    /** Your pages an hour, by eye and by ear, once you've finished it. A comic's pages don't compare. */
    val speeds: List<BookSpeed> = emptyList(),
    /** Your own day, YYYY-MM-DD. */
    val today: String = LocalDate.now().toString(),
    /** For the day to finish it by. Null while that isn't known, and for a book you're done with. */
    val finish: DayToFinish? = null,
    /** Null while it isn't known. */
    val private: Boolean? = null,
    val loading: Boolean = true,
    /** Something couldn't be loaded. What came before stays. */
    val failed: Boolean = false,
    val page: Page = Page.Loading,
    /** Your copy was here and isn't anymore. */
    val gone: Boolean = false,
) {
    enum class Page { Loading, Shown, NotFound, Failed }

    val title: String get() = copy?.book?.title ?: book?.title.orEmpty()
    val authors: List<String> get() = copy?.book?.authors ?: book?.authors.orEmpty()
    val coverUrl: String? get() = copy?.coverUrl ?: book?.coverUrl
    val comicKind: String? get() = copy?.book?.comicKind ?: book?.comicKind

    /** The run an issue of yours is from. */
    val run: ComicSeries? get() = book?.run { if (copy != null && isIssue && metronSeriesId != null && seriesName != null) ComicSeries(metronSeriesId, seriesName, kind = Comics.ISSUE) else null }

    /** A single comic issue is read, not finished, and nobody times it. */
    val isIssue: Boolean get() = comicKind == Comics.ISSUE
}

/** One book's page, for as long as it's open. Your copy is the shelf's; the rest is asked for here. */
class BookModel(private val backend: Backend, private val shelf: ShelfModel, val bookId: String, private val shops: Boolean = Shops.SHOWN, notes: Notes? = null) : ViewModel() {
    /** What was asked for here. [asked] once an answer was in, good or bad. */
    private data class Rest(
        val book: BookRow? = null,
        val details: BookDetails? = null,
        val ratings: BookRatings? = null,
        val collects: Collects? = null,
        val copies: GetACopy? = null,
        val readers: BookReaders? = null,
        val readersFailed: Boolean = false,
        val addedByMe: Boolean = false,
        val log: List<LogEvent>? = null,
        val logFailed: Boolean = false,
        val speeds: List<BookSpeed> = emptyList(),
        val asked: Boolean = false,
        val unknown: Boolean = false,
        val loading: Boolean = true,
        val failed: Boolean = false,
    )

    private val rest = MutableStateFlow(Rest())
    private var had = false
    private var opened = false

    private val turn = Mutex()

    /** When the last answer about your people was asked for. */
    private var askedAt = 0L

    /** The lines you, your friends and clubmates saved from it. */
    val quotes = SavedQuotes(backend, shelf, bookId, viewModelScope, notes)
    private var asking: Job? = null

    val state: StateFlow<BookState> = combine(shelf.books, shelf.stats, shelf.private, shelf.state, rest) { _, _, _, _, _ -> now() }
        .stateIn(viewModelScope, SharingStarted.Eagerly, now())

    init {
        ask()
        // Your log is asked for again with your books: after a log, a finish, an Undo.
        viewModelScope.launch {
            combine(shelf.books, shelf.loads) { _, loads -> shelf.byBook(bookId)?.id to loads }.distinctUntilChanged().collect { (id) -> if (id != null) readLog(id) }
        }
        viewModelScope.launch {
            combine(shelf.books, shelf.loads) { _, loads -> shelf.byBook(bookId)?.timesSpeed() to loads }.distinctUntilChanged().collectLatest { (timed) -> if (timed == true) readSpeeds() }
        }
        // What's said beside the title counts the chapters.
        viewModelScope.launch {
            shelf.chapterChanges(bookId).drop(1).collectLatest {
                try {
                    readDetails()
                } catch (_: BackendError) {
                    // They're right the next time the page is asked for.
                }
            }
        }
        // What you may see of others depends on where you are yourself, and you may be one of them.
        viewModelScope.launch { merge(shelf.spoilerChanges(bookId), shelf.loads.drop(1).map {}).conflate().collect { readReaders() } }
    }

    private fun now(): BookState {
        val copy = shelf.byBook(bookId)
        if (copy != null) had = true
        val known = rest.value
        val stats = shelf.stats.value
        return BookState(
            copy, known.book, known.details, known.ratings, known.collects, known.copies, known.readers, known.readersFailed,
            canSetKind = known.book?.let { it.metronSeriesId == null && (it.comicKind == null || known.addedByMe) } ?: false,
            log = known.log,
            estimate = copy?.let { stats?.estimates?.get(it.id) },
            speeds = if (copy?.timesSpeed() == true) known.speeds else emptyList(),
            today = stats?.today ?: LocalDate.now().toString(),
            finish = stats?.takeIf { it.known && copy?.canHaveDay == true }?.finishPlan(copy!!.id),
            private = copy?.let { shelf.private.value?.contains(it.id) },
            loading = known.loading, failed = known.failed || known.readersFailed || copy != null && known.logFailed,
            page = when {
                copy != null -> BookState.Page.Shown
                // Whether it's yours isn't known, so nothing may say it isn't.
                shelf.books.value == null -> if (shelf.state.value is ShelfState.Failed) BookState.Page.Failed else BookState.Page.Loading
                known.book != null -> BookState.Page.Shown
                known.unknown -> BookState.Page.NotFound
                known.asked && known.failed -> BookState.Page.Failed
                else -> BookState.Page.Loading
            },
            gone = had && copy == null && shelf.books.value != null,
        )
    }

    /** The page is on the screen. Whoever you came back from may have changed what's here: you unfriended them, or answered them. */
    suspend fun shown() {
        val before = shelf.loads.value
        shelf.load()
        // Books that just came bring your people with them.
        if (opened && shelf.loads.value == before) readReaders()
        if (opened) quotes.load()
        opened = true
    }

    /** Everything once more, your books first. */
    suspend fun reload() {
        shelf.refresh()
        shelf.byBook(bookId)?.let { readLog(it.id) }
        val asking = ask()
        quotes.load()
        asking.join()
    }

    /** Asked for only when something needs them. */
    suspend fun chapters(): ChapterLists = backend.chapters(bookId)

    private fun ask(): Job {
        asking?.cancel()
        rest.update { it.copy(loading = true) }
        return viewModelScope.launch {
            var failed = false
            coroutineScope {
                part({ failed = true }) {
                    val book = backend.book(bookId)
                    val mine = book?.comicKind != null && book.metronSeriesId == null && backend.addedByMe(bookId)
                    rest.update { it.copy(book = book ?: it.book, unknown = book == null, addedByMe = mine) }
                }
                part({ failed = true }) { readDetails() }
                part({ failed = true }) {
                    val ratings = backend.ratings(bookId)
                    rest.update { it.copy(ratings = ratings) }
                }
                part({ failed = true }) {
                    val collects = backend.collects(bookId)
                    rest.update { it.copy(collects = collects) }
                }
                launch { readReaders() }
                // Beside the point of the page, so it says nothing when these don't come.
                part({}) {
                    val print = Shops.printBooks()
                    val copies = backend.copies(bookId, print)?.shown(shops, print)
                    rest.update { it.copy(copies = copies) }
                }
            }
            rest.update { it.copy(asked = true, loading = false, failed = failed) }
        }.also { asking = it }
    }

    /** One question, whose failure leaves the others alone. */
    private fun CoroutineScope.part(onFailure: () -> Unit, work: suspend () -> Unit) = launch {
        try {
            work()
        } catch (_: BackendError) {
            onFailure()
        }
    }

    private suspend fun readDetails() {
        val details = backend.details(bookId)
        rest.update { it.copy(details = details ?: it.details) }
    }

    /** One question at a time, so an older answer never comes in after a newer one. */
    private suspend fun readReaders() {
        val since = Ticks.next()
        turn.withLock {
            // Asked while this was waiting: that answer knows it all.
            if (askedAt > since) return
            val at = Ticks.next()
            try {
                val readers = coroutineScope {
                    val people = async { backend.bookPeople(bookId) }
                    val cards = async { backend.bookReviews(bookId) }
                    val times = async { backend.finishTimes(bookId) }
                    val clubs = async { backend.clubsOn(bookId) }
                    BookReaders(people.await(), cards.await(), times.await(), clubs.await(), at)
                }
                askedAt = at
                rest.update { it.copy(readers = readers, readersFailed = false) }
            } catch (_: BackendError) {
                rest.update { it.copy(readersFailed = true) }
            }
        }
    }

    private fun ShelfRow.timesSpeed() = status == "finished" && book.comicKind == null

    private suspend fun readSpeeds() {
        val speeds = try {
            backend.readingSpeeds(bookId)
        } catch (_: BackendError) {
            // Beside the point of the page, like where else to have the book.
            return
        }
        rest.update { it.copy(speeds = speeds) }
    }

    suspend fun report(userId: String, reason: ReportReason, details: String): Outcome = reported { backend.report(userId, reason, details) }

    /** The series your copy is named after, which only your whole library tells. */
    fun titleSeries(copyId: String): TitleSeries? = Series.byTitle(shelf.books.value.orEmpty().associate { it.id to it.seriesSource() })[copyId]

    private suspend fun readLog(copyId: String) {
        val log = try {
            backend.log(copyId)
        } catch (_: BackendError) {
            rest.update { it.copy(logFailed = true) }
            return
        }
        rest.update { it.copy(log = log, logFailed = false) }
    }
}
