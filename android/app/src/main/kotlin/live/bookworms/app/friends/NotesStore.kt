package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.book.reported
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookNotes
import live.bookworms.app.data.FriendNote
import live.bookworms.app.data.FriendNotesBackend
import live.bookworms.app.data.NotesForYou
import live.bookworms.app.data.WaitingNote
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.NoteKind
import live.bookworms.rules.ReportReason

/** What friends sent you that's open. Null until it's known, and maybe [old] when the last try to ask it failed. */
data class KnownNotes(val forYou: NotesForYou? = null, val old: Old? = null)

/** The same of everything between you and your friends about one book. */
data class KnownBookNotes(val notes: BookNotes? = null, val old: Old? = null)

/**
 * The books friends recommend to each other and the notes they leave at a spot in one, for every page
 * that shows some of them, and the only thing that changes them. The database decides what you may read,
 * so nothing of it is kept on the phone and nothing shows before it's saved.
 *
 * Each of your [moves] in a book may open one that waits, so then those are asked for again. Whoever
 * you block is out of all of it from that moment on.
 */
class NotesStore(private val backend: FriendNotesBackend, friends: FriendStore, val notes: Notes, moves: Flow<Unit>, private val now: () -> Instant = Instant::now) : ViewModel() {
    private val said = MutableStateFlow(KnownNotes())
    private val saidOfBooks = MutableStateFlow(emptyMap<String, KnownBookNotes>())
    private val blocked = friends.lists.filterNotNull().map { lists -> lists.blocked.mapTo(HashSet()) { it.id } }.onStart { emit(HashSet()) }

    val forYou: StateFlow<KnownNotes> = combine(said, blocked) { all, blocked ->
        all.copy(forYou = all.forYou?.run { NotesForYou(recommended.from(blocked), reached.from(blocked), waiting.ahead(blocked)) })
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownNotes())

    /** Of each book that was asked about, by its id. */
    val books: StateFlow<Map<String, KnownBookNotes>> = combine(saidOfBooks, blocked) { all, blocked ->
        all.mapValues { (_, one) -> one.copy(notes = one.notes?.run { BookNotes(received.from(blocked), sent.filter { it.recipient?.id !in blocked }, waiting.ahead(blocked)) }) }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, emptyMap())

    private fun List<FriendNote>.from(blocked: Set<String>) = filter { it.author?.id !in blocked }
    private fun List<WaitingNote>.ahead(blocked: Set<String>) = filter { it.author.id !in blocked }

    // One question at a time of each kind. What was saved is laid over the answers in turn, so an older one never undoes it.
    private val turn = Mutex()
    private val booksTurn = Mutex()
    private var askedAt: Instant? = null

    init {
        viewModelScope.launch {
            moves.collectLatest {
                askedAt = null
                if (said.value.forYou?.run { waiting.isNotEmpty() || recommended.isNotEmpty() } == true) load(force = true)
                for ((book, known) in saidOfBooks.value) if (known.notes?.waiting?.isNotEmpty() == true) loadBook(book)
            }
        }
    }

    /** What's for you. Not again when it was just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        turn.withLock { if (force || askedAt.let { it == null || Duration.between(it, now()) >= FriendStore.GAP }) ask() }
    }.join()

    private suspend fun ask() {
        askedAt = null
        val at = now()
        try {
            val all = backend.notesForYou(at - Duration.ofDays(FriendNotes.REACHED_DAYS.toLong()))
            said.value = KnownNotes(all)
            askedAt = at
        } catch (e: BackendError) {
            said.update { it.copy(old = e.old()) }
        }
    }

    suspend fun loadBook(bookId: String) = viewModelScope.launch {
        booksTurn.withLock {
            val known = try {
                KnownBookNotes(backend.bookNotes(bookId))
            } catch (e: BackendError) {
                (saidOfBooks.value[bookId] ?: KnownBookNotes()).copy(old = e.old())
            }
            saidOfBooks.update { it + (bookId to known) }
        }
    }.join()

    private fun BackendError.old() = if (isOffline) Old.Offline else Old.Failed

    // Sending

    private data class Letter(val to: String, val bookId: String, val kind: NoteKind, val percent: Int?, val words: String?) {
        /** The next try of it, its words or place changed or not. */
        val about get() = Triple(to, bookId, kind)
    }

    /** One whose answer got lost, and what there was before it. */
    private class Unheard(val letter: Letter, val before: Set<String>)

    private val unheard = HashMap<Triple<String, String, NoteKind>, Unheard>()

    /** The books that something is on its way about. */
    private val sending = mutableSetOf<String>()

    /**
     * To each of these friends, one after the other, who are told. [arrived] hears of each that has it,
     * and when that's all of them the note says so. Some may get it while others can't.
     */
    suspend fun send(bookId: String, to: List<String>, kind: NoteKind, percent: Int?, words: String, arrived: (String) -> Unit = {}): Outcome {
        if (to.isEmpty()) return Outcome.Failed("Pick at least one friend.")
        if (!sending.add(bookId)) return Outcome.Busy
        return viewModelScope.outlasting(notes) {
            try {
                sendAll(bookId, to.map { Letter(it, bookId, kind, percent.takeIf { kind == NoteKind.Spot }, words.trim().ifEmpty { null }) }, kind, arrived)
            } finally {
                sending -= bookId
            }
        }
    }

    private suspend fun sendAll(bookId: String, letters: List<Letter>, kind: NoteKind, arrived: (String) -> Unit): Outcome {
        // One whose answer gets lost can only be told from those before it.
        val before = try {
            backend.sentNotes(bookId)
        } catch (e: BackendError) {
            return Outcome.Failed(e.why())
        }
        val ids = before.mapTo(HashSet()) { it.id }
        var gone = 0
        var problem: String? = null
        for (letter in letters) {
            val earlier = unheard.remove(letter.about)
            val stop = when {
                earlier == null || before.none { it.says(earlier.letter, earlier.before) } -> post(letter, earlier?.before ?: ids)
                earlier.letter == letter -> null
                // There's only ever one recommendation, and the database says so.
                kind == NoteKind.Recommend -> post(letter, ids)
                else -> Stop("The note you tried before did get there. Send this one again to leave it too.", false)
            }
            if (stop == null) {
                gone++
                arrived(letter.to)
            } else {
                problem = problem ?: stop.words
                if (stop.all) break
            }
        }
        if (gone > 0 && bookId in saidOfBooks.value) loadBook(bookId)
        val told = FriendNotes.told(kind, gone)
        if (problem == null) notes.show(told)
        return problem?.let { Outcome.Failed(if (gone > 0) "$told Some didn't go through: $it" else it) } ?: Outcome.Saved
    }

    /** Why one didn't go, and whether none after it will either. */
    private class Stop(val words: String, val all: Boolean)

    private fun FriendNote.says(letter: Letter, before: Set<String>) =
        id !in before && recipient?.id == letter.to && kind == letter.kind && percent?.roundToInt() == letter.percent && body == letter.words

    /** Null once it's there. */
    private suspend fun post(letter: Letter, before: Set<String>): Stop? {
        try {
            backend.sendFriendNote(letter.to, letter.bookId, letter.kind, letter.percent, letter.words)
            return null
        } catch (e: BackendError) {
            if (!e.isUnsure) return Stop(e.why(), e.code == FriendNotesBackend.TOO_MANY)
            val sent = try {
                backend.sentNotes(letter.bookId)
            } catch (_: BackendError) {
                null
            }
            if (sent?.any { it.says(letter, before) } == true) return null
            // It may still be on its way, so the next try looks once more.
            unheard[letter.about] = Unheard(letter, before)
            return Stop(e.why(), e.isOffline || sent == null)
        }
    }

    private fun BackendError.why() = forReader ?: FriendNotes.says("").unlessOffline(this)

    // Taking away

    private val going = mutableSetOf<String>()

    /** One you sent, or one that was sent to you: it's gone for both. */
    suspend fun remove(id: String): Outcome = away(id, "Couldn't remove that. Try again.") { backend.deleteFriendNote(id) }

    /** A recommendation that isn't for you. Who sent it isn't told. */
    suspend fun dismiss(id: String): Outcome = away(id, "Couldn't put that away. Try again.") { backend.dismissRecommendation(id) }

    /** You have the book now. One that the database still has open, because it was yours before or only you may know of it, is put away. */
    suspend fun had(id: String) {
        load(force = true)
        if (said.value.forYou?.recommended?.any { it.id == id } == true) dismiss(id)
    }

    private suspend fun away(id: String, failed: String, work: suspend () -> Unit): Outcome = if (!going.add(id)) Outcome.Busy else viewModelScope.outlasting(notes) {
        try {
            twice(work)
            without(id)
        } catch (e: BackendError) {
            if (e.code == BackendError.GONE) without(id) else Outcome.Failed(failed.unlessOffline(e))
        } finally {
            going -= id
        }
    }

    private suspend fun without(id: String): Outcome {
        fun List<FriendNote>.rest() = filter { it.id != id }
        turn.withLock { said.update { all -> all.copy(forYou = all.forYou?.run { copy(recommended.rest(), reached.rest()) }) } }
        booksTurn.withLock { saidOfBooks.update { all -> all.mapValues { (_, one) -> one.copy(notes = one.notes?.run { copy(received.rest(), sent.rest()) }) } } }
        return Outcome.Saved
    }

    suspend fun report(id: String, reason: ReportReason, details: String): Outcome = reported { backend.reportFriendNote(id, reason, details) }
}
