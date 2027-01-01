package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.BookVia
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.Shelving
import live.bookworms.rules.Signal
import live.bookworms.rules.Words

/**
 * Puts books in your library, wherever they were found. One that's there already moves instead, which
 * is [BookActions]' to do, and it says where from.
 *
 * It goes on when the page that asked for it goes away, and ends when you sign out.
 */
class Adding(
    private val backend: Backend,
    private val shelf: ShelfModel,
    private val actions: BookActions,
    private val counts: Counts = NoCounts,
    private val today: () -> String = { LocalDate.now().toString() },
) : ViewModel() {
    private val ids = MutableStateFlow<Map<String, String>>(emptyMap())

    /** The catalog's id for each book that got one here, by all it's known by. [idOf] looks one up. */
    val known: StateFlow<Map<String, String>> = ids.asStateFlow()

    private val working = MutableStateFlow<Set<String>>(emptySet())

    /** The books something is being done with, by their [key]. */
    val busy: StateFlow<Set<String>> = working.asStateFlow()

    /** Your copy of a book found somewhere, once it's known to be yours. */
    fun copy(book: FoundBook): ShelfRow? = ids.value.idOf(book)?.let(shelf::byBook)

    /**
     * With [tell] it's said where a new book went, for where nothing shows it. [onto] puts your copy
     * on a shelf of your own. One you have already keeps its place then.
     */
    suspend fun add(book: FoundBook, status: String, tell: Boolean = false, onto: Onto? = null): Outcome = once(book.key) { via ->
        tried(book.title) { if (onto != null) onto(shelved(inCatalog(book), status, book.pageCount).also { if (it.isNew) cameIn(it, status, via) }.copyId) else place(inCatalog(book), status, book.pageCount, via) { SearchMatch.statusLabel(status)?.takeIf { tell }?.let { "Added to $it" } } }
    }

    /**
     * Several at once, on Want to read. What's in your library already stays as it is. What went in
     * counts when some didn't, and asking again does the rest.
     */
    suspend fun addAll(books: List<FoundBook>): Outcome = once(books.map { it.key }.toSet()) { via ->
        val new = mutableListOf<FoundBook>()
        var there = 0
        val unsure = mutableListOf<FoundBook>()
        var problem: BackendError? = null
        val room = Semaphore(AT_ONCE)
        coroutineScope {
            for (book in books) launch {
                room.withPermit {
                    // Without a connection the rest won't go in either.
                    if (problem?.isOffline == true) return@withPermit
                    try {
                        val id = inCatalog(book)
                        if (shelf.byBook(id) == null && backend.shelve(id, "want_to_read", book.pageCount) != null) new += book else there++
                    } catch (e: BackendError) {
                        problem = e
                        if (e.isUnsure) unsure += book
                    }
                }
            }
        }
        if (new.isNotEmpty() || problem == null || unsure.isNotEmpty()) shelf.refresh()
        new += unsure.filter { copy(it) != null }
        for (book in new) counted(copy(book), "want_to_read", via)
        val added = new.size
        val failed = books.size - added - there
        val error = problem
        when {
            failed > 0 && added == 0 && error != null -> Outcome.Failed(error.forReader ?: "Couldn't add those books. ${BookActions.reason(error)}")
            else -> {
                val some = Words.counted(books.size - there, "book")
                actions.notes.show(
                    when {
                        failed > 0 -> "Added ${Words.formatCount(added)} of $some to Want to read. Try again for the rest."
                        added == 0 -> "They're all in your library already."
                        else -> "Added $some to Want to read"
                    },
                )
                Outcome.Saved
            }
        }
    }

    /** One issue or volume of a comic, which gets its details on the way. */
    suspend fun addIssue(issue: ComicIssue, status: String): Outcome = once(issue.key) { via ->
        tried(issue.title) {
            val added = backend.addComic(issue)
            ids.update { it + (issue.key to added.bookId) }
            place(added.bookId, status, added.pageCount, via, comic = true) { added.collects?.let { Comics.collectsAdded(it.read, it.total) } ?: "Added to ${SearchMatch.statusLabel(status)}" }
        }
    }

    /** All of a comic's run, or what comes up to its issue [through]: wanted, or read on [day] (YYYY-MM-DD). What's in your library already stays as it is. */
    suspend fun addSeries(series: ComicSeries, status: String, through: Double? = null, day: String? = null): Outcome = once(series.key) {
        try {
            val added = backend.addSeries(series, status, through, day)
            shelf.refresh()
            if (added > 0) counts.count(Signal.bookAdded(status, BookVia.Series, comic = true))
            actions.notes.show(if (added == 0 && through != null) "You'd already read all of those." else Comics.addedMessage(added, status, series.kind))
            Outcome.Saved
        } catch (e: BackendError) {
            // Some of it may be in. Asking again does the rest.
            if (e.isUnsure) shelf.refresh()
            Outcome.Failed(e.forReader ?: "${if (through == null) "Couldn't add that series." else "Couldn't mark those issues read."} ${BookActions.reason(e)}")
        }
    }

    /** Read before you added it: on [day] (YYYY-MM-DD) or one you don't remember. No reading time counts. */
    suspend fun alreadyRead(book: FoundBook, day: String?, rating: Int?): Outcome = once(book.key) { via ->
        tried(book.title) {
            var new: Put? = null
            try {
                // Wanted first: a book that's finished at once would be finished today.
                val put = shelved(inCatalog(book), "want_to_read", book.pageCount)
                if (put.isNew) new = put
                val copy = put.copyId
                backend.finishEarlier(copy, day)
                if (rating != null) backend.saveCopy(copy, listOf(CopyChange.Rating(rating)))
            } catch (e: BackendError) {
                // Some of it may be saved. The page shows what is, and trying again does the rest.
                val there = shelf.refresh() && copy(book)?.let { it.status == "finished" && it.finishedOn == day && (rating == null || it.rating == rating) } == true
                if (!e.isUnsure || !there) throw e
            }
            shelf.refresh()
            new?.let { counted(shelf.row(it.copyId), "finished", via) }
            Outcome.Saved
        }
    }

    /** The id to open a book's page with. Null when there's none to be had, and then [say] tells why. */
    suspend fun open(book: FoundBook, say: (String) -> Unit): String? = idTo("open", book, say)

    /** The same, to [verb] it with. */
    suspend fun idTo(verb: String, book: FoundBook, say: (String) -> Unit): String? {
        var id: String? = null
        val outcome = once(book.key, told = false) {
            try {
                id = inCatalog(book)
                Outcome.Saved
            } catch (e: BackendError) {
                Outcome.Failed("Couldn't $verb ${book.title}. ${BookActions.reason(e)}")
            }
        }
        if (outcome is Outcome.Failed) say(outcome.words)
        return id
    }

    /** The catalog's id for a book, which goes in now if it isn't there yet. Your library stays as it is. */
    suspend fun inCatalog(book: FoundBook): String =
        ids.value.idOf(book) ?: backend.addToCatalog(book).also { id -> ids.update { it + book.names.associateWith { id } } }

    /** The same for an issue of a comic. */
    suspend fun inCatalog(issue: ComicIssue): String = ids.value.idOf(issue) ?: backend.addComic(issue).bookId.also { id -> ids.update { it + (issue.key to id) } }

    /** Your copy of a book, and whether it's new. */
    private class Put(val copyId: String, val isNew: Boolean)

    private suspend fun shelved(bookId: String, status: String, pages: Int?): Put {
        shelf.byBook(bookId)?.let { return Put(it.id, isNew = false) }
        val made = try {
            backend.shelve(bookId, status, pages)
        } catch (e: BackendError) {
            if (!e.isUnsure || !shelf.refresh()) throw e
            return shelf.byBook(bookId)?.let { Put(it.id, isNew = it.status == status) } ?: throw e
        }
        if (made != null) return Put(made, isNew = true)
        // It was added somewhere else.
        val there = shelf.refresh()
        return shelf.byBook(bookId)?.let { Put(it.id, isNew = false) } ?: throw BackendError(if (there) 500 else null, "library", "A copy that couldn't be found")
    }

    /** A new copy is there. */
    private suspend fun cameIn(put: Put, status: String, via: BookVia, comic: Boolean = false) {
        shelf.refresh()
        counted(shelf.row(put.copyId), status, via, comic)
    }

    private fun counted(copy: ShelfRow?, status: String, via: BookVia, comic: Boolean = false) = counts.count(Signal.bookAdded(status, via, comic || copy?.book?.comicKind != null))

    private suspend fun place(bookId: String, status: String, pages: Int?, via: BookVia, comic: Boolean = false, told: () -> String? = { null }): Outcome {
        val put = shelved(bookId, status, pages)
        val row = shelf.row(put.copyId)
        if (put.isNew || row == null) {
            if (put.isNew) cameIn(put, status, via, comic) else shelf.refresh()
            told()?.let { actions.notes.show(it) }
            return Outcome.Saved
        }
        val notice = Shelving.notice(row.status, status)
        return when {
            row.status == status -> Outcome.Saved.also { if (notice != null) actions.notes.show(notice) }
            status == "finished" -> actions.finishEarlier(row, today(), notice)
            else -> actions.setStatus(row, status, notice)
        }
    }

    private suspend fun tried(title: String, work: suspend () -> Outcome): Outcome = try {
        work()
    } catch (e: BackendError) {
        Outcome.Failed(e.forReader ?: "Couldn't add $title. ${BookActions.reason(e)}")
    }

    /** Without [told] nobody hears that it failed once the page that asked is gone. */
    private suspend fun once(key: String, told: Boolean = true, work: suspend (BookVia) -> Outcome): Outcome = once(setOf(key), told, work)

    private suspend fun once(keys: Set<String>, told: Boolean = true, work: suspend (BookVia) -> Outcome): Outcome {
        if (keys.any { it in working.value }) return Outcome.Busy
        working.update { it + keys }
        // You may be on another page by the time it's there.
        val via = BookVia.from(counts.screen)
        return viewModelScope.outlasting(actions.notes.takeIf { told }) {
            try {
                work(via)
            } finally {
                working.update { it - keys }
            }
        }
    }

    private companion object {
        /** How many books go in side by side. */
        const val AT_ONCE = 4
    }
}

/** Puts a copy on a shelf of your own. */
typealias Onto = suspend (copyId: String) -> Outcome

/** What tells two results of a search apart (BookCandidate.id on the iPhone). */
val FoundBook.key: String get() = bookId ?: isbn13 ?: openLibraryId ?: googleBooksId ?: (title + "|" + authors.joinToString())

/** Its numbers in the catalogs. Two answers for one book can have different ones, and share one. */
private val FoundBook.names: Set<String> get() = setOfNotNull(key, isbn13, openLibraryId, googleBooksId)

/** Book Worms' id for a book, once it's known. */
fun Map<String, String>.idOf(book: FoundBook): String? = book.bookId ?: book.names.firstNotNullOfOrNull(::get)

/**
 * Counts a book as added right here from the moment it's asked for. It would leave its place when it
 * comes to your library before the last answer does.
 */
suspend fun MutableList<String>.counting(book: FoundBook, add: suspend () -> Outcome): Outcome {
    val isNew = book.key !in this
    if (isNew) this += book.key
    return add().also { if (isNew && it != Outcome.Saved) this -= book.key }
}

private val ComicIssue.key: String get() = "comic $metronId"

fun Map<String, String>.idOf(issue: ComicIssue): String? = this[issue.key]

internal val ComicSeries.key: String get() = "series $metronSeriesId"
