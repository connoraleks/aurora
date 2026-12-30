package live.bookworms.app.book

import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.NewQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.outlasting
import live.bookworms.rules.Quotes
import live.bookworms.rules.ReportReason

/** What's known of the lines saved from a book. */
data class QuotesState(
    val mine: List<SavedQuote> = emptyList(),
    val others: List<SavedQuote> = emptyList(),
    /** How many wait further on, in words. */
    val locked: String? = null,
    /** Yours that have the book, the ones reading it now first. */
    val clubs: List<ClubRead> = emptyList(),
    /** Whether swear words in others' are covered. */
    val covers: Boolean = true,
    /** Once they came. */
    val known: Boolean = false,
    /** They couldn't be loaded, or not again. What came before stays. */
    val failed: Boolean = false,
)

/**
 * The lines saved from one book, for as long as its page is open ([scope]). Changes go one after the
 * other, also when the page is left. When an answer gets lost, the database is asked what it has
 * before anything is said or sent again.
 */
class SavedQuotes(private val backend: Backend, private val shelf: ShelfModel, private val bookId: String, scope: CoroutineScope, private val notes: Notes?) {
    private val now = MutableStateFlow(QuotesState())
    val state: StateFlow<QuotesState> = now.asStateFlow()

    private val turn = Mutex()

    private class Unsure(val quote: NewQuote, val before: Int)

    /** Whether this one was saved isn't known. */
    private var unsure: Unsure? = null

    /** Whether this was said in a club isn't known. */
    private var unsaid: Post? = null

    /** On their way to a club. */
    private val posting = mutableSetOf<Post>()

    private data class Post(val clubBookId: String, val words: String, val percent: Double)

    init {
        scope.launch { load() }
        // What you may see of others' depends on where you are yourself.
        scope.launch {
            shelf.spoilerChanges(bookId).collectLatest {
                // Not knowing what that is now, none show.
                if (ask() != null) now.update { it.copy(others = emptyList(), locked = null) }
            }
        }
    }

    suspend fun load() = coroutineScope {
        launch { ask() }
        launch {
            try {
                val clubs = backend.clubsReading(bookId).filter { it.status != "upcoming" }.sortedBy { it.status != "current" }
                now.update { it.copy(clubs = clubs) }
            } catch (_: BackendError) {
                // Then there's none to post to.
            }
        }
        Unit
    }

    /** How often they were asked for, and which of those the ones that show are from. */
    private var asked = 0
    private var from = 0

    /** What went wrong, if it did. An answer that comes after a later one's is old, and changes nothing. */
    private suspend fun ask(): BackendError? = ask(++asked)

    private suspend fun ask(turn: Int): BackendError? = try {
        val fresh = backend.quotes(bookId)
        val covers = fresh.quotes.any { !it.mine } && try {
            backend.me()?.filterProfanity ?: true
        } catch (_: BackendError) {
            true
        }
        val (mine, others) = fresh.quotes.partition { it.mine }
        if (turn > from) {
            from = turn
            now.update { it.copy(mine = mine, others = others, locked = Quotes.locked(fresh.lockedCount, fresh.nextLockedPercent), covers = covers, known = true, failed = false) }
        }
        null
    } catch (e: BackendError) {
        if (turn > from) now.update { it.copy(failed = true) }
        e
    }

    private infix fun SavedQuote.says(quote: NewQuote) = body == quote.body && note == quote.note && place == quote.place && onlyMe == quote.onlyMe

    private fun count(quote: NewQuote) = now.value.mine.count { it says quote }

    /** Saves a new one, or the changes to the one with this [id]. */
    suspend fun save(id: String?, quote: NewQuote): Outcome = if (id == null) add(quote) else change(
        id, { backend.changeQuote(id, quote) }, { it != null && it says quote },
    ) { it.copy(body = quote.body, note = quote.note, percent = quote.place.percent, placeLabel = quote.place.label, visibility = if (quote.onlyMe) "private" else "shelf", pinned = it.pinned && !quote.onlyMe) }

    private suspend fun add(quote: NewQuote): Outcome = inTurn {
        unsure?.takeIf { it.quote == quote }?.let { last ->
            ask()?.let { return@inTurn Outcome.Failed(why(it)) }
            unsure = null
            if (count(quote) > last.before) return@inTurn Outcome.Saved
        }
        val before = count(quote)
        try {
            backend.addQuote(bookId, quote)
            ask()
            Outcome.Saved
        } catch (e: BackendError) {
            if (e.isUnsure) {
                if (ask() == null && count(quote) > before) return@inTurn Outcome.Saved
                // It may still be on its way, so the next try looks once more.
                unsure = Unsure(quote, before)
            }
            Outcome.Failed(why(e))
        }
    }

    suspend fun pin(id: String, pinned: Boolean): Outcome = change(id, { backend.pinQuote(id, pinned) }, { it?.pinned == pinned }) { it.copy(pinned = pinned) }

    suspend fun delete(id: String): Outcome = change(id, { backend.deleteQuote(id) }, { it == null }) { null }

    /** [arrived] looks at what the database has of it, and [then] is what it is after the change. */
    private suspend fun change(id: String, work: suspend () -> Unit, arrived: (SavedQuote?) -> Boolean, then: (SavedQuote) -> SavedQuote?): Outcome = inTurn {
        try {
            work()
            now.update { state -> state.copy(mine = state.mine.mapNotNull { if (it.id == id) then(it) else it }) }
            ask()
            Outcome.Saved
        } catch (e: BackendError) {
            val asked = (e.isUnsure || e.code == BackendError.GONE) && ask() == null
            if (asked && e.isUnsure && arrived(now.value.mine.find { it.id == id })) Outcome.Saved else Outcome.Failed(why(e))
        }
    }

    /** Into a club's discussion, with your note, at its place. Only one with a place can go. */
    suspend fun post(quote: SavedQuote, club: ClubRead): Outcome {
        val post = Post(club.clubBookId, Quotes.comment(quote.body, quote.note), quote.percent ?: return Outcome.Failed(CANT_POST))
        return if (!posting.add(post)) Outcome.Busy else inTurn {
            try {
                send(post, quote.placeLabel)
            } finally {
                posting -= post
            }
        }
    }

    private suspend fun send(post: Post, label: String?): Outcome {
        try {
            if (post == unsaid) {
                val there = post.isThere()
                unsaid = null
                if (there) return Outcome.Saved
            }
            backend.postQuote(post.clubBookId, post.words, post.percent, label)
            return Outcome.Saved
        } catch (e: BackendError) {
            if (e.isUnsure) {
                // As with one that's saved.
                unsaid = post
                try {
                    if (post.isThere()) {
                        unsaid = null
                        return Outcome.Saved
                    }
                } catch (_: BackendError) {
                    // Then the next try asks.
                }
            }
            return Outcome.Failed(if (e.isOffline) BookActions.OFFLINE else if (e.code == "42501") "Couldn't post that. Are you still in this club?" else CANT_POST)
        }
    }

    private suspend fun Post.isThere() = backend.hasPosted(clubBookId, words, percent)

    suspend fun report(id: String, reason: ReportReason, details: String): Outcome = try {
        backend.reportQuote(id, reason, details)
        Outcome.Saved
    } catch (_: BackendError) {
        Outcome.Failed("Couldn't send the report. Try again.")
    }

    private suspend fun inTurn(work: suspend () -> Outcome): Outcome = shelf.viewModelScope.outlasting(notes) { turn.withLock { work() } }

    private fun why(e: BackendError): String = e.forReader ?: when {
        e.isOffline -> BookActions.OFFLINE
        e.code == BackendError.GONE -> "That quote is gone. It may have been deleted on another device."
        else -> BookActions.DIDNT_SAVE
    }

    private companion object {
        const val CANT_POST = "Couldn't post that. Try again."
    }
}
