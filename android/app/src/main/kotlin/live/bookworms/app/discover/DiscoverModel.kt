package live.bookworms.app.discover

import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MoreLike
import live.bookworms.app.data.Taste
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Genres

/** Discover: rows of suggestions, narrowed to a genre or a length, by a taste of yours. */
class DiscoverModel(private val backend: Backend, parts: SuggestionParts, start: String? = null, clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    private val picked = MutableStateFlow(start to null as String?)

    /** The genre's slug and the length's key. */
    val filter: StateFlow<Pair<String?, String?>> = picked.asStateFlow()

    private val answers = MutableStateFlow<Taste?>(null)

    /** Null until your answers came. Saving others then would wipe them. */
    val taste: StateFlow<Taste?> = answers.asStateFlow()

    val list = Suggestions(viewModelScope, parts, clock) {
        val (genre, length) = picked.value
        coroutineScope {
            val mine = async { askTaste() }
            backend.discover(genre = genre, length = length).also { mine.await() }
        }
    }

    /** Asks for your answers. False when they didn't come. */
    suspend fun askTaste(): Boolean = try {
        answers.value = backend.taste()
        true
    } catch (_: BackendError) {
        false
    }

    fun shown() = list.shown()

    fun narrow(genre: String?, length: String?) {
        if (genre to length == picked.value) return
        picked.value = genre to length
        list.load(anew = true)
    }

    /** The one that's picked, then yours, then what many read. */
    fun genres(picked: String?): List<String> = (listOfNotNull(picked) + taste.value?.genres.orEmpty() + Genres.POPULAR).distinct().filter { it !in taste.value?.avoid.orEmpty() }

    suspend fun saveTaste(taste: Taste): Outcome = try {
        backend.saveTaste(taste)
        answers.value = taste
        list.load(anew = true)
        Outcome.Saved
    } catch (e: BackendError) {
        Outcome.Failed("Couldn't save. ${BookActions.reason(e)}")
    }

    /** For the books you loved. */
    suspend fun search(query: String): List<FoundBook> = backend.searchBooks(query)
}

/** "More like" one book. */
class MoreLikeModel(backend: Backend, parts: SuggestionParts, val like: MoreLike, clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    val list = Suggestions(viewModelScope, parts, clock) { backend.moreLike(like) }
}
