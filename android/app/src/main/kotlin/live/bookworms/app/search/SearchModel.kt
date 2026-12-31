package live.bookworms.app.search

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.Author
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch

/** What you're looking for. Clubs join when those are in the app. */
enum class SearchScope(val title: String) {
    /** The best of every kind in one list, so nobody says first what they're looking for. */
    Top("Top Results"),
    Books("Books"), Series("Series"), Comics("Comics"), Authors("Authors"), People("People"),
}

enum class Looking { Idle, Loading, Done, Failed }

/** What the catalogs said to [query], the words in the box. */
data class FoundNow(
    val query: String = "",
    /** While they're [Looking.Loading], the ones from before or the quick answer's. */
    val books: List<FoundBook> = emptyList(),
    val booksAre: Looking = Looking.Idle,
    val authors: List<Author> = emptyList(),
    val authorsAre: Looking = Looking.Idle,
    val bookSeries: List<BookSeries> = emptyList(),
    val bookSeriesAre: Looking = Looking.Idle,
    val comics: List<ComicSeries> = emptyList(),
    /** An issue you named, such as "Saga 12". */
    val issues: List<ComicIssue> = emptyList(),
    val comicsAre: Looking = Looking.Idle,
    /** Why there are no comics, when the website says. */
    val comicsWhy: String? = null,
    val people: List<Person> = emptyList(),
    val peopleAre: Looking = Looking.Idle,
) {
    /** What's still to be shown once [words] are in the box: the books and people that fit them too. */
    internal fun on(words: String) = FoundNow(words, books.filter { SearchMatch.score(words, it.title, it.authors) > 0 }, people = Friends.match(people, words))
}

/** Asks the catalogs a moment after you stop typing, and keeps what you looked for on this phone. */
class SearchModel(private val backend: Backend, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val now = MutableStateFlow(FoundNow())
    val found: StateFlow<FoundNow> = now.asStateFlow()

    private val past = MutableStateFlow<List<String>>(emptyList())

    /** What you looked for before, the latest first. */
    val recent: StateFlow<List<String>> = past.asStateFlow()

    private var scope = SearchScope.Top
    private val asking = mutableListOf<Job>()

    init {
        viewModelScope.launch {
            val saved = copies.read(userId, RECENT, words).orEmpty()
            past.update { new -> new.foldRight(saved) { query, all -> SearchMatch.remember(all, query) } }
        }
    }

    /** [text] is in the box, and you're looking in [scope]. What's known for these words isn't asked again. */
    fun look(text: String, scope: SearchScope) {
        this.scope = scope
        val query = text.trim()
        if (query != now.value.query) {
            asking.forEach(Job::cancel)
            asking.clear()
            now.update { if (query.length < SearchMatch.MIN_QUERY) FoundNow(query) else it.on(query) }
        }
        if (query.length < SearchMatch.MIN_QUERY) return
        fun wants(its: SearchScope) = scope == SearchScope.Top || scope == its
        val long = query.length >= SearchMatch.MIN_LOOKUP
        if (wants(SearchScope.Books) && now.value.booksAre.open) after(PAUSE, { it.copy(booksAre = Looking.Loading) }) { books(query) }
        if (wants(SearchScope.Authors) && long && now.value.authorsAre.open) after(PAUSE, { it.copy(authorsAre = Looking.Loading) }) { authors(query) }
        if (wants(SearchScope.People) && now.value.peopleAre.open) after(PAUSE, { it.copy(peopleAre = Looking.Loading) }) { people(query) }
        // Slow ones that failed are asked again in their own scope only: they limit how often they're asked.
        fun slow(its: SearchScope, are: Looking, enough: Boolean) = if (scope == its) enough && are.open else wants(its) && long && are == Looking.Idle
        if (slow(SearchScope.Series, now.value.bookSeriesAre, long)) after(SERIES_PAUSE, { it.copy(bookSeriesAre = Looking.Loading) }) { series(query) }
        if (slow(SearchScope.Comics, now.value.comicsAre, true)) after(COMICS_PAUSE, { it.copy(comicsAre = Looking.Loading) }) { comics(query) }
    }

    /** Asks once more for what didn't come. */
    fun again() = look(now.value.query, scope)

    private val Looking.open get() = this == Looking.Idle || this == Looking.Failed

    /** Typing on cancels it, so an answer is always to the words that are there. */
    private fun after(pause: Duration, waiting: (FoundNow) -> FoundNow, ask: suspend CoroutineScope.() -> Unit) {
        now.update(waiting)
        asking += viewModelScope.launch {
            delay(pause)
            ask()
        }
    }

    private suspend fun books(query: String) = coroutineScope {
        // What's known at once shows first, and the whole answer replaces it. Without one it stays.
        val quick = launch(start = CoroutineStart.UNDISPATCHED) {
            val some = try {
                backend.searchBooks(query, quick = true)
            } catch (_: BackendError) {
                emptyList()
            }
            now.update { it.copy(books = some) }
        }
        val all = try {
            backend.searchBooks(query)
        } catch (_: BackendError) {
            null
        }
        if (all == null) quick.join() else quick.cancel()
        now.update { if (all == null) it.copy(booksAre = Looking.Failed) else it.copy(books = all, booksAre = Looking.Done) }
    }

    private suspend fun authors(query: String) = try {
        val found = backend.searchAuthors(query)
        now.update { it.copy(authors = found, authorsAre = Looking.Done) }
    } catch (_: BackendError) {
        now.update { it.copy(authorsAre = Looking.Failed) }
    }

    private suspend fun series(query: String) = try {
        val found = backend.searchSeries(query)
        now.update { it.copy(bookSeries = found, bookSeriesAre = Looking.Done) }
    } catch (_: BackendError) {
        now.update { it.copy(bookSeriesAre = Looking.Failed) }
    }

    private suspend fun people(query: String) = try {
        val found = backend.findPeople(query)
        now.update { it.copy(people = found, peopleAre = Looking.Done) }
    } catch (_: BackendError) {
        now.update { it.copy(peopleAre = Looking.Failed) }
    }

    private suspend fun comics(query: String) = try {
        val found = backend.searchComics(query)
        now.update { it.copy(comics = found.series, issues = found.issues, comicsAre = Looking.Done, comicsWhy = null) }
    } catch (e: BackendError) {
        now.update { it.copy(comicsAre = Looking.Failed, comicsWhy = e.forReader) }
    }

    fun remember(query: String) = keep(SearchMatch.remember(past.value, query))
    fun forgetRecent() = keep(emptyList())

    private fun keep(all: List<String>) {
        if (all == past.value) return
        past.value = all
        viewModelScope.launch { copies.write(userId, RECENT, words, all) }
    }

    private companion object {
        val PAUSE = 300.milliseconds
        val SERIES_PAUSE = 500.milliseconds
        val COMICS_PAUSE = 700.milliseconds
        const val RECENT = "searches"
        val words = ListSerializer(String.serializer())
    }
}
