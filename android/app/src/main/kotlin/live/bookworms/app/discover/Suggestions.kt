package live.bookworms.app.discover

import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.clubs.OpenVotes
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.outlasting
import live.bookworms.rules.Dismissal
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow

/** What Discover, "More like this" and an award's page have in common: rows of books, and what's known of each. */
data class SuggestionsNow(
    /** Null until they come. */
    val rows: List<SuggestionRow>? = null,
    /** They didn't come, and there are none from before. */
    val failed: Boolean = false,
    /** Not shown on this phone before, by their key. */
    val fresh: Set<String> = emptySet(),
    /** Put on Want to read right here. */
    val added: Set<String> = emptySet(),
    /** The status of the ones in your library. */
    val standing: Map<String, String> = emptyMap(),
)

/** What every list of suggestions works with. */
class SuggestionParts(val shelf: ShelfModel, val adding: Adding, val dismissals: Dismissals, val tastes: Tastes, val seen: SeenSuggestions, val notes: Notes, val votes: OpenVotes)

/** The books you turned down, on whichever page. It goes on when that page is gone, and so does its Undo. */
class Dismissals(private val backend: Backend, private val notes: Notes) : ViewModel() {
    private val keys = MutableStateFlow<Set<String>>(emptySet())
    val gone: StateFlow<Set<String>> = keys.asStateFlow()

    suspend fun dismiss(item: Suggestion, why: Dismissal): Outcome {
        keys.update { it + item.key }
        return viewModelScope.outlasting(notes) {
            try {
                backend.dismiss(item, why)
                notes.show(why.note(item.pageCount, item.candidate.authors.firstOrNull())) { bringBack(item.key) }
                Outcome.Saved
            } catch (e: BackendError) {
                keys.update { it - item.key }
                Outcome.Failed("Couldn't save. ${BookActions.reason(e)}")
            }
        }
    }

    private fun bringBack(key: String) {
        viewModelScope.launch {
            try {
                backend.bringBack(key)
                keys.update { it - key }
            } catch (e: BackendError) {
                notes.show("Couldn't bring it back. ${BookActions.reason(e)}")
            }
        }
    }
}

/** Which suggestions this phone has shown, for the "New" mark. The very first time nothing is, since everything would be. */
class SeenSuggestions(private val copies: SavedCopies, private val userId: String) {
    /** Remembers [keys], and answers the ones that weren't there. */
    suspend fun markNew(keys: List<String>): Set<String> {
        val seen = copies.read(userId, NAME, words)
        val fresh = keys.toSet() - seen.orEmpty().toSet()
        if (fresh.isNotEmpty()) copies.write(userId, NAME, words, (seen.orEmpty() + fresh).takeLast(MOST))
        return if (seen == null) emptySet() else fresh
    }

    private companion object {
        const val NAME = "suggestions seen"
        const val MOST = 1500
        val words = ListSerializer(String.serializer())
    }
}

/**
 * A page's rows, as [ask] answers them. One you turned down is left out until you take that back,
 * and one you've begun or read since, except on a list that stays whole. What it shows isn't
 * "New" the next time, unless it's only a [taste]. [wanted] hears of each that got on Want to read here.
 */
class Suggestions(
    private val scope: CoroutineScope, private val parts: SuggestionParts, private val clock: () -> Long, private val taste: Boolean = false, private val wanted: (Suggestion) -> Unit = {}, private val ask: suspend () -> List<SuggestionRow>,
) {
    private data class Rest(val rows: List<SuggestionRow>? = null, val failed: Boolean = false, val fresh: Set<String> = emptySet(), val added: Set<String> = emptySet())

    private val rest = MutableStateFlow(Rest())
    private val adding = parts.adding

    /** The clubs that could have one of them. */
    val votes: OpenVotes get() = parts.votes

    /** The books something is being done with, by their own key. */
    val busy: StateFlow<Set<String>> get() = adding.busy
    private var asking: Job? = null
    private var cameAt = 0L

    val now: StateFlow<SuggestionsNow> = combine(rest, parts.dismissals.gone, parts.shelf.books, adding.known) { _, _, _, _ -> standing() }
        .stateIn(scope, SharingStarted.Eagerly, SuggestionsNow())

    private fun standing(): SuggestionsNow {
        val (rows, failed, fresh, added) = rest.value
        val gone = parts.dismissals.gone.value
        val statuses = rows.orEmpty().flatMap { it.items }.distinctBy { it.key }
            .mapNotNull { item -> (adding.copy(item.found)?.status ?: item.shelf ?: "want_to_read".takeIf { item.onShelf })?.let { item.key to it } }.toMap()
        val left = rows?.mapNotNull { row ->
            val items = row.items.filter { it.whole || it.key !in gone && statuses[it.key].let { status -> status == null || status == "want_to_read" } }
            if (items.isEmpty()) null else row.copy(items = items)
        }
        return SuggestionsNow(left, failed, fresh, added, statuses)
    }

    /** The page is on the screen. */
    fun shown() {
        scope.launch { parts.shelf.load() }
        if (asking?.isActive != true && (rest.value.rows == null || clock() - cameAt > OLD)) load()
    }

    /** Asks for the rows. [anew] when they'll be others, so the ones that are there go first. */
    fun load(anew: Boolean = false): Job {
        asking?.cancel()
        rest.update { if (anew) Rest(added = it.added) else it.copy(failed = false) }
        return scope.launch {
            try {
                val rows = ask().distinctBy { it.key }.map { row -> row.copy(items = row.items.distinctBy { it.key }) }
                // An award's list is the same for everyone: nothing on it is news.
                val fresh = if (taste) emptySet() else parts.seen.markNew(rows.flatMap { it.items }.filter { !it.whole }.map { it.key })
                cameAt = clock()
                rest.update { it.copy(rows = rows, failed = false, fresh = fresh) }
            } catch (_: BackendError) {
                rest.update { it.copy(failed = it.rows == null) }
            }
        }.also { asking = it }
    }

    /** They're nobody's to see anymore. */
    fun forget() {
        asking?.cancel()
        rest.value = Rest()
    }

    suspend fun open(item: Suggestion, say: (String) -> Unit): String? = adding.open(item.found, say)

    suspend fun want(item: Suggestion): Outcome = adding.add(item.found, "want_to_read").also { outcome ->
        if (outcome == Outcome.Saved) {
            rest.update { it.copy(added = it.added + item.key) }
            wanted(item)
        }
    }

    suspend fun start(item: Suggestion): Outcome = adding.add(item.found, "reading").also { settled(item, it) }

    /** Read before, on a day nobody asks for. */
    suspend fun read(item: Suggestion, rating: Int?): Outcome = adding.alreadyRead(item.found, null, rating).also { outcome ->
        settled(item, outcome)
        if (outcome == Outcome.Saved) parts.notes.show("Added ${item.candidate.title} to your read books.")
    }

    /** A list that stays whole counts how many of it you've read. */
    private fun settled(item: Suggestion, outcome: Outcome) {
        if (outcome == Outcome.Saved && item.whole) load()
    }

    /** For what's told once the page or its sheet may be gone. */
    fun tell(words: String) = parts.notes.show(words)

    suspend fun dismiss(item: Suggestion, why: Dismissal): Outcome = parts.dismissals.dismiss(item, why)

    private companion object {
        const val OLD = 60 * 60_000L
    }
}

/** The book, by its place in the catalog when it has one. */
val Suggestion.found: FoundBook get() = candidate.copy(bookId = bookId ?: candidate.bookId, pageCount = candidate.pageCount ?: pages)
