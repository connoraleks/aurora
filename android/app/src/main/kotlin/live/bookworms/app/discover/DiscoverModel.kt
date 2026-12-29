package live.bookworms.app.discover

import android.os.SystemClock
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MoreLike
import live.bookworms.app.data.Taste
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Genres

/** Your answers to "Tune your picks", which every Discover page goes by. */
class Tastes(private val backend: Backend, private val notes: Notes) : ViewModel() {
    private val answers = MutableStateFlow<Taste?>(null)

    /** Null until they came. */
    val now: StateFlow<Taste?> = answers.asStateFlow()

    private val saves = MutableStateFlow(0)

    /** Goes up each time they're saved. */
    val saved: StateFlow<Int> = saves.asStateFlow()

    /** Null when they didn't come. */
    suspend fun ask(): Taste? = try {
        backend.taste().also { answers.value = it }
    } catch (_: BackendError) {
        null
    }

    suspend fun save(taste: Taste): Outcome = viewModelScope.outlasting(notes) {
        try {
            backend.saveTaste(taste)
            answers.value = taste
            saves.update { it + 1 }
            Outcome.Saved
        } catch (e: BackendError) {
            Outcome.Failed("Couldn't save. ${BookActions.reason(e)}")
        }
    }
}

/** Discover: rows of suggestions, narrowed to a genre or a length, by a taste of yours. */
class DiscoverModel(private val backend: Backend, private val parts: SuggestionParts, start: String? = null, clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    private val picked = MutableStateFlow(start to null as String?)

    /** The genre's slug and the length's key. */
    val filter: StateFlow<Pair<String?, String?>> = picked.asStateFlow()

    /** Null until your answers came. */
    val taste: StateFlow<Taste?> get() = parts.tastes.now

    val list = Suggestions(viewModelScope, parts, clock) {
        val (genre, length) = picked.value
        coroutineScope {
            val mine = async { askTaste() }
            backend.discover(genre = genre, length = length).also { mine.await() }
        }
    }

    init {
        // Also when they were tuned on another page.
        viewModelScope.launch { parts.tastes.saved.drop(1).collect { list.load(anew = true) } }
    }

    /** Your answers as they are now, or null when they didn't come. Saving others then would wipe them. */
    suspend fun askTaste(): Taste? = parts.tastes.ask()

    fun shown() = list.shown()

    fun narrow(genre: String?, length: String?) {
        if (genre to length == picked.value) return
        picked.value = genre to length
        list.load(anew = true)
    }

    /** The one that's picked, then yours, then what many read. */
    fun genres(picked: String?): List<String> = (listOfNotNull(picked) + taste.value?.genres.orEmpty() + Genres.POPULAR).distinct().filter { it !in taste.value?.avoid.orEmpty() }

    suspend fun saveTaste(taste: Taste): Outcome = parts.tastes.save(taste)

    /** For the books you loved. */
    suspend fun search(query: String): List<FoundBook> = backend.searchBooks(query)
}

/** "More like" one book. */
class MoreLikeModel(backend: Backend, parts: SuggestionParts, val like: MoreLike, clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    val list = Suggestions(viewModelScope, parts, clock) { backend.moreLike(like) }
}
