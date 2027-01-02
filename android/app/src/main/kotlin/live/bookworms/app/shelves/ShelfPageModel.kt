package live.bookworms.app.shelves

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.book.reported
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Chat
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.WebLinks
import live.bookworms.rules.Words

/**
 * The shelf [id] on its own page, a friend's or yours, and all that's done there. What may be seen of it, the
 * database says each time. Your own is always as [mine] has it, so what you change there shows at once.
 *
 * A change goes on when the page closes. When an answer gets lost, the page is asked for again before anything is said.
 */
class ShelfPageModel(
    private val backend: Backend,
    private val activity: ActivityStore,
    private val friends: FriendStore,
    private val mine: MyShelves,
    private val books: StateFlow<List<ShelfRow>?>,
    /** Each time your books or your shelves have changed at the database. */
    private val moves: Flow<Unit>,
    /** Asks for your library once more. */
    private val refresh: suspend () -> Unit,
    val notes: Notes,
    val id: String,
) : ViewModel() {
    /** [at]: when it was asked for (Ticks). [gone]: there is no such shelf for you. [old]: the last try to ask failed. */
    data class Page(val shelf: SharedShelf? = null, val at: Long = 0, val gone: Boolean = false, val old: Old? = null)

    /** As the database last said. */
    private val known = MutableStateFlow(Page())
    val page: StateFlow<Page> = combine(known, friends.lists, mine.all, books) { now, lists, shelves, rows ->
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        val shelf = now.shelf ?: return@combine now
        if (shelf.owner.id in blocked) Page(gone = true)
        else now.copy(shelf = shelf.without(blocked).let { if (it.viewer == ShelfViewer.Owner) it.yours(shelves, rows) else it.marked(rows) })
    }.stateIn(viewModelScope, SharingStarted.Eagerly, Page())

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()

    /** Books of which nobody could say whether the suggestion got there. */
    private val unsure = HashSet<String>()

    /** For as long as the page shows: asks, and again each time something it shows may have changed. */
    suspend fun watch() {
        val blocks = friends.lists.filterNotNull().map { lists -> lists.blocked.mapTo(HashSet()) { it.id } }.distinctUntilChanged().drop(1).map {}
        merge(flowOf(Unit), moves, blocks).conflate().collect { load() }
    }

    suspend fun load() {
        turn.withLock {
            known.value = try {
                val now = activity.shelf(id)
                Page(now?.shelf, now?.at ?: 0, gone = now == null)
            } catch (e: BackendError) {
                known.value.copy(old = if (e.isOffline) Old.Offline else Old.Failed)
            }
        }
        if (changedElsewhere()) {
            refresh()
            mine.load()
        }
    }

    /** Whether the database has your shelf otherwise than this phone: you changed it on another device. */
    private fun changedElsewhere(): Boolean {
        val page = known.value
        val said = page.shelf?.takeIf { page.old == null && it.viewer == ShelfViewer.Owner } ?: return false
        val here = said.yours(mine.all.value, books.value)
        fun SharedShelf.kept() = listOf(name, description.orEmpty(), numbered, audience, books.map { it.copyId })
        return said.kept() != here.kept()
    }

    fun again() {
        viewModelScope.launch { load() }
    }

    // Your own

    /** Puts it in friends' Activity, once. */
    suspend fun share(): Outcome = change(SharedShelves.shareError(null), { it.sharedAt != null }, { it.copy(sharedAt = it.sharedAt ?: "${Instant.now()}") }) { backend.shareShelf(id) }

    /** What each friend's message with its link is called until it's there: with the same id for every try it can't arrive twice. */
    internal val sending = HashMap<String, String>()

    /** Its link to one friend, as a message from you called [clientId]. [sent] gets the chat it's in. */
    suspend fun sendTo(friend: Person, clientId: String, sent: (chat: String) -> Unit): Outcome = viewModelScope.outlasting(notes) {
        val shelf = page.value.shelf?.takeIf { it.viewer == ShelfViewer.Owner && it.audience != ShelfAudience.Private } ?: return@outlasting Outcome.Failed("A shelf only you can see can't be sent.")
        var chat: String? = null
        try {
            twice { chat = backend.chatWith(friend.id) }
            chat?.let { twice { backend.sendMessage(it, clientId, SharedShelves.message(shelf.name, WebLinks.shelf(shelf.id)), null, null) } }
        } catch (e: BackendError) {
            return@outlasting Outcome.Failed(when (e.code) {
                "42501" -> if (chat == null) "You can only message friends." else "Couldn't send it. They may have messages turned off."
                "54000" -> Chat.sendProblem(e.code, offline = false)
                else -> "Couldn't send it. Try again.".unlessOffline(e)
            })
        }
        chat?.let(sent)
        Outcome.Saved
    }

    /** Why that book is on it. Nothing takes the note off. */
    suspend fun note(copyId: String, words: String): Outcome {
        val note = words.trim().ifEmpty { null }
        val noted = { shelf: SharedShelf -> shelf.copy(books = shelf.books.map { if (it.copyId == copyId) it.copy(note = note) else it }) }
        return change("Couldn't save the note. Try again.", { shelf -> shelf.books.any { it.copyId == copyId && it.note == note } }, noted) { backend.noteOnShelf(id, copyId, note) }
    }

    /** Yes puts the book at the end, and in your library when it's new there. */
    suspend fun decide(suggestion: String, add: Boolean): Outcome = viewModelScope.outlasting(notes) {
        val book = page.value.shelf?.suggestions?.find { it.id == suggestion }?.book
        try {
            backend.decideSuggestion(suggestion, add)
        } catch (e: BackendError) {
            load()
            val now = asked()
            val answered = e.isUnsure && now != null && now.suggestions.none { it.id == suggestion }
            val done = answered && (!add || now.books.any { it.book.sameAs(book) })
            if (!done) return@outlasting Outcome.Failed(if (answered || e.code == BackendError.GONE) TAKEN_BACK else "Couldn't save that. Try again.".unlessOffline(e))
        }
        becomes { it.answered(suggestion) }
        if (add) {
            refresh()
            mine.load()
        }
        load()
        Outcome.Saved
    }

    // A friend's

    suspend fun answer(words: String): Outcome = activity.answerShelf(id, words, known.value.shelf?.replies.orEmpty().mapTo(HashSet()) { it.id }).also { load() }

    /** Yours, or anybody's under your own shelf. */
    suspend fun removeReply(reply: String): Outcome = activity.removeShelfReply(id, reply).also { load() }

    /** [words] are why it belongs there. Whose shelf it is decides. */
    suspend fun suggest(bookId: String, words: String): Outcome = viewModelScope.outlasting(notes) {
        try {
            backend.suggestForShelf(id, bookId, words.trim().ifEmpty { null })
        } catch (e: BackendError) {
            load()
            val now = asked()
            val waits = now?.suggestions.orEmpty().any { it.book.id == bookId }
            val sent = if (e.isUnsure) waits else bookId in unsure && e.message?.contains(SharedShelves.SUGGESTED_ALREADY) == true
            if (e.isUnsure && now == null) unsure += bookId
            if (!sent) return@outlasting Outcome.Failed(SharedShelves.suggestionError(e.message, Words.firstName(page.value.shelf?.owner?.displayName ?: "Your friend")).unlessOffline(e))
        }
        unsure -= bookId
        load()
        Outcome.Saved
    }

    suspend fun takeBack(suggestion: String): Outcome =
        change("Couldn't take it back. It may have been answered already.", { shelf -> shelf.suggestions.none { it.id == suggestion } }, { it.answered(suggestion) }) { backend.takeBackSuggestion(suggestion) }

    /** What you don't have of it goes on your Want to read. [said] gets what came of it. */
    suspend fun addMissing(said: (String) -> Unit): Outcome = viewModelScope.outlasting(notes) {
        val before = page.value.shelf?.missing
        val added = try {
            backend.addShelfToList(id)
        } catch (e: BackendError) {
            load()
            val after = asked()?.missing
            val fewer = if (e.isUnsure && before != null && after != null) before - after else 0
            if (fewer > 0) fewer else return@outlasting Outcome.Failed(e.forReader ?: "Couldn't add them. Try again.".unlessOffline(e))
        }
        refresh()
        load()
        said(SharedShelves.added(added))
        Outcome.Saved
    }

    /** A shelf of your own with the same books. [made] gets its id once it's there with them. */
    suspend fun copy(made: (id: String) -> Unit): Outcome = viewModelScope.outlasting(notes) {
        var copy: String? = null
        mine.copyOf(id, page.value.shelf?.name.orEmpty()) { copy = it }.also {
            copy?.let { id ->
                // Its books may be new in your library.
                refresh()
                load()
                made(id)
            }
        }
    }

    suspend fun report(reason: ReportReason, details: String): Outcome = reported { backend.reportShelf(id, reason, details.trim().ifEmpty { null }) }
    suspend fun reportReply(reply: String, reason: ReportReason, details: String): Outcome = reported { backend.reportShelfReply(reply, reason, details.trim().ifEmpty { null }) }

    /** What the database just said, when it did. */
    private fun asked(): SharedShelf? = known.value.takeIf { it.old == null }?.shelf

    private fun becomes(change: (SharedShelf) -> SharedShelf) = known.update { it.copy(shelf = it.shelf?.let(change)) }
    private fun SharedShelf.answered(suggestion: String) = copy(suggestions = suggestions.filter { it.id != suggestion })

    /** What's saved shows as it was [changed], also when the page can't be asked again. */
    private suspend fun change(failed: String, arrived: (SharedShelf) -> Boolean, changed: (SharedShelf) -> SharedShelf, save: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        val error = try {
            save()
            becomes(changed)
            null
        } catch (e: BackendError) {
            e
        }
        load()
        if (error == null || error.isUnsure && asked()?.let(arrived) == true) Outcome.Saved else Outcome.Failed(error.forReader ?: failed.unlessOffline(error))
    }

    /** With the name, the audience, the order and the books it has on this phone, and the notes the database has. */
    private fun SharedShelf.yours(shelves: List<MyShelf>?, rows: List<ShelfRow>?): SharedShelf {
        val shelf = shelves?.find { it.id == id } ?: return this
        val entries = books.associateBy { it.copyId }
        val copies = rows.orEmpty().associateBy { it.id }
        val stand = shelf.books.mapNotNull { copyId ->
            entries[copyId] ?: copies[copyId]?.let { SharedShelf.Entry(copyId, SpaceBook(it.bookId, it.book.title, it.book.authors, it.coverUrl)) }
        }
        return copy(name = shelf.name, description = shelf.description, numbered = shelf.numbered, audience = ShelfAudience.of(shelf.audience), books = stand, count = stand.size)
    }

    /** With how you stand with each book now. A book you just added isn't missing anymore. */
    private fun SharedShelf.marked(rows: List<ShelfRow>?): SharedShelf {
        if (rows == null) return this
        val (byId, byKey) = rows.groupBy { it.bookId } to rows.groupBy { SearchMatch.bookKey(it.book.title, it.book.authors.firstOrNull()) }
        val now = books.map { entry ->
            val yours = (byId[entry.book.id].orEmpty() + byKey[entry.book.key()].orEmpty()).minByOrNull { ORDER.indexOf(it.status).let { at -> if (at < 0) ORDER.size else at } }
            yours?.let { entry.copy(mine = SharedShelf.Mine(it.status, it.percent)) } ?: entry
        }
        val new = books.indices.count { books[it].mine == null && now[it].mine != null }
        return copy(books = now, missing = missing?.let { maxOf(0, it - new) })
    }

    private fun SpaceBook.key() = SearchMatch.bookKey(title, authors.firstOrNull())
    private fun SpaceBook.sameAs(other: SpaceBook?) = other != null && (id == other.id || key() == other.key())

    private companion object {
        const val TAKEN_BACK = "That suggestion was taken back, or you answered it on another device."

        /** Which of several copies of one book counts, as the database picks it. */
        val ORDER = listOf("finished", "reading", "want_to_read")
    }
}
